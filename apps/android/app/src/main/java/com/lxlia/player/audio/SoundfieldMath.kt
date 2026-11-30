package com.lxlia.player.audio

import org.json.JSONObject
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tanh

/**
 * 跨端自组声场核心空间数学、子低音分频、声学校准啁啾与二进制协议编解码。
 * 与 Windows (`shared/soundfield-math.cjs`) 和 HarmonyOS (`SoundfieldMath.ets`) 保持逐字段与算法完全一致。
 */
object SoundfieldMath {
    const val PORT = 41236
    const val PROTOCOL_ID = "lxmine-soundfield/1"
    const val PCM_HEADER_BYTES = 24
    const val DEFAULT_SAMPLE_RATE = 48000
    const val PCM_PACKET_FRAMES = 320 // 6.67ms @ 48kHz stereo = 1280B + 24B = 1304B (< 1400B MTU)
    const val PCM_FLAG_PROBE = 1 // Silent internal 48kHz stereo quality probe packet (never played to speakers)
    const val TARGET_LEAD_MS = 180

    val ROLES = listOf("auto", "full", "left", "right", "center", "sub", "surround")

    fun roleLabel(role: String): String = when (role) {
        "full" -> "全频立体声"
        "left" -> "左声道 L"
        "right" -> "右声道 R"
        "center" -> "中置人声 C"
        "sub" -> "低音增强 Sub"
        "surround" -> "环绕氛围 S"
        else -> "自动空间"
    }

    fun roleShort(role: String): String = when (role) {
        "full" -> "全频"
        "left" -> "L"
        "right" -> "R"
        "center" -> "C"
        "sub" -> "Sub"
        "surround" -> "环绕"
        else -> "自动"
    }

    data class PresetSpec(val id: String, val label: String, val desc: String)

    val PRESETS = listOf(
        PresetSpec("auto", "自动空间", "按画布方位与距离自动分配声道与延迟"),
        PresetSpec("stereo20", "立体声 2.0", "双设备精准分担左右声道"),
        PresetSpec("desktop21", "桌面 2.1", "主设备立体声 + 辅助设备补强低频/中置"),
        PresetSpec("surround", "影院环绕", "前左右 + 后场环绕沉浸铺满房间"),
        PresetSpec("party", "派对全向", "全部设备全频同响，拉满大声压"),
    )

    data class SpatialWeights(
        val role: String,
        val badge: String,
        val ll: Float,
        val lr: Float,
        val rl: Float,
        val rr: Float,
        val subLowPass: Boolean,
        val autoHaasDelayMs: Float,
    )

    data class LayoutSlot(val x: Float, val y: Float, val role: String)

    class SubFilterState(sampleRate: Int = DEFAULT_SAMPLE_RATE, cutoffHz: Double = 130.0) {
        var sampleRate: Int = sampleRate.coerceAtLeast(8000)
        var b0 = 1.0; var b1 = 0.0; var b2 = 0.0; var a1 = 0.0; var a2 = 0.0
        var z1 = 0.0; var z2 = 0.0

        init { configure(this.sampleRate, cutoffHz) }

        fun configure(fsRaw: Int, cutoffHz: Double = 130.0) {
            val fs = fsRaw.coerceAtLeast(8000)
            sampleRate = fs
            val w0 = 2.0 * PI * cutoffHz / fs
            val cw = cos(w0)
            val sw = sin(w0)
            val alpha = sw / (2.0 * 0.70710678)
            val a0 = 1.0 + alpha
            b0 = ((1.0 - cw) / 2.0) / a0
            b1 = (1.0 - cw) / a0
            b2 = ((1.0 - cw) / 2.0) / a0
            a1 = (-2.0 * cw) / a0
            a2 = (1.0 - alpha) / a0
        }

        fun reset() { z1 = 0.0; z2 = 0.0 }

        fun process(x: Double): Double {
            val y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }
    }

    fun hashSessionId(sid: String): Int {
        var h = 0x811C9DC5.toInt()
        for (i in sid.indices) {
            h = h xor sid[i].code
            h *= 0x01000193
        }
        return h
    }

    fun resolveSpatialWeights(role: String, x: Float, y: Float, maxRadius: Float = 1.0f): SpatialWeights {
        val nx = x.coerceIn(-1f, 1f)
        val ny = y.coerceIn(-1f, 1f)
        val r = hypot(nx.toDouble(), ny.toDouble()).toFloat()
        val effRole = if (role in ROLES) role else "auto"
        val safeMax = maxRadius.coerceIn(0.2f, 1.42f)
        val distDiffMeters = (safeMax - r).coerceAtLeast(0f) * 2.7f
        val autoHaas = if (effRole == "full") 0f else (((distDiffMeters / 0.343f) * 10f).coerceIn(0f, 120f).roundToInt() / 10f)

        var ll = 1f; var lr = 0f; var rl = 0f; var rr = 1f
        var subLp = false
        var badge = roleShort(effRole)

        when (effRole) {
            "full" -> { ll = 1f; lr = 0f; rl = 0f; rr = 1f }
            "left" -> { ll = 1f; lr = 0f; rl = 1f; rr = 0f }
            "right" -> { ll = 0f; lr = 1f; rl = 0f; rr = 1f }
            "center" -> { ll = 0.65f; lr = 0.65f; rl = 0.65f; rr = 0.65f }
            "sub" -> { ll = 0.72f; lr = 0.72f; rl = 0.72f; rr = 0.72f; subLp = true }
            "surround" -> { ll = 0.62f; lr = -0.38f; rl = -0.38f; rr = 0.62f }
            else -> {
                val pan = (nx * 1.18f).coerceIn(-1f, 1f)
                val angle = ((pan + 1f) * PI / 4.0)
                val wL = cos(angle).toFloat()
                val wR = sin(angle).toFloat()
                when {
                    ny > 0.28f -> {
                        ll = wL * 0.85f + 0.18f; lr = wR * 0.55f - 0.18f
                        rl = wL * 0.55f - 0.18f; rr = wR * 0.85f + 0.18f
                        badge = when {
                            nx < -0.18f -> "SL"
                            nx > 0.18f -> "SR"
                            else -> "S"
                        }
                    }
                    abs(nx) < 0.16f && ny < -0.12f -> {
                        ll = 0.78f; lr = 0.36f; rl = 0.36f; rr = 0.78f
                        badge = "C"
                    }
                    nx <= -0.35f -> {
                        ll = minOf(1f, wL * 1.15f); lr = wR * 0.35f
                        rl = minOf(1f, wL * 1.05f); rr = wR * 0.45f
                        badge = "L"
                    }
                    nx >= 0.35f -> {
                        ll = wL * 0.45f; lr = minOf(1f, wR * 1.05f)
                        rl = wL * 0.35f; rr = minOf(1f, wR * 1.15f)
                        badge = "R"
                    }
                    else -> {
                        ll = wL * 1.12f; lr = wR * 0.28f
                        rl = wL * 0.28f; rr = wR * 1.12f
                        badge = "全频"
                    }
                }
            }
        }
        return SpatialWeights(effRole, badge, ll, lr, rl, rr, subLp, autoHaas)
    }

    fun layoutForPreset(presetId: String, count: Int): List<LayoutSlot> {
        val n = count.coerceAtLeast(1)
        return when (presetId) {
            "party" -> (0 until n).map { i ->
                val a = (i.toDouble() / n) * PI * 2.0 - PI / 2.0
                LayoutSlot((cos(a) * 0.55).toFloat().coerceIn(-0.85f, 0.85f), (sin(a) * 0.55).toFloat().coerceIn(-0.85f, 0.85f), "full")
            }
            "stereo20" -> if (n == 1) listOf(LayoutSlot(0f, -0.55f, "full")) else buildList {
                add(LayoutSlot(-0.62f, -0.48f, "left"))
                add(LayoutSlot(0.62f, -0.48f, "right"))
                for (i in 2 until n) add(LayoutSlot(if (i % 2 == 0) -0.55f else 0.55f, 0.48f, "surround"))
            }
            "desktop21" -> when (n) {
                1 -> listOf(LayoutSlot(0f, -0.55f, "full"))
                2 -> listOf(LayoutSlot(0f, -0.52f, "full"), LayoutSlot(0f, 0.42f, "sub"))
                else -> buildList {
                    add(LayoutSlot(-0.58f, -0.50f, "left"))
                    add(LayoutSlot(0.58f, -0.50f, "right"))
                    add(LayoutSlot(0f, 0.45f, "sub"))
                    for (i in 3 until n) add(LayoutSlot(0f, -0.65f, "center"))
                }
            }
            "surround" -> {
                val slots = listOf(
                    LayoutSlot(-0.64f, -0.54f, "left"),
                    LayoutSlot(0.64f, -0.54f, "right"),
                    LayoutSlot(-0.66f, 0.54f, "surround"),
                    LayoutSlot(0.66f, 0.54f, "surround"),
                    LayoutSlot(0f, -0.68f, "center"),
                    LayoutSlot(0f, 0.66f, "sub"),
                )
                (0 until n).map { slots[it % slots.size] }
            }
            else -> {
                val slots = listOf(
                    LayoutSlot(-0.56f, -0.48f, "auto"),
                    LayoutSlot(0.56f, -0.48f, "auto"),
                    LayoutSlot(-0.58f, 0.46f, "auto"),
                    LayoutSlot(0.58f, 0.46f, "auto"),
                    LayoutSlot(0f, -0.64f, "auto"),
                    LayoutSlot(0f, 0.62f, "auto"),
                )
                (0 until n).map { slots[it % slots.size] }
            }
        }
    }

    fun softClip(x: Float): Float = when {
        x > 0.85f -> 0.85f + 0.14f * tanh(((x - 0.85f) / 0.14f).toDouble()).toFloat()
        x < -0.85f -> -0.85f + 0.14f * tanh(((x + 0.85f) / 0.14f).toDouble()).toFloat()
        else -> x
    }

    /** Process interleaved Short stereo PCM -> byte array Int16LE + RMS level. */
    fun processNodePcm(
        src: ShortArray,
        frameCount: Int,
        weights: SpatialWeights,
        gain: Float,
        subState: SubFilterState?,
        outBytes: ByteArray,
        outOffset: Int = 0,
    ): Float {
        val g = gain.coerceIn(0f, 1.5f)
        var sumSq = 0.0
        var pos = outOffset
        for (i in 0 until frameCount) {
            val lIn = src[i * 2] / 32768f
            val rIn = src[i * 2 + 1] / 32768f
            val oL: Float
            val oR: Float
            if (weights.subLowPass && subState != null) {
                val mono = (lIn + rIn) * 0.7071
                val y = subState.process(mono).toFloat()
                val boosted = softClip(y * 1.45f * g)
                oL = boosted
                oR = boosted
            } else {
                oL = softClip((lIn * weights.ll + rIn * weights.lr) * g)
                oR = softClip((lIn * weights.rl + rIn * weights.rr) * g)
            }
            sumSq += (oL * oL + oR * oR) * 0.5
            val sL = (oL * 32767f).roundToInt().coerceIn(-32768, 32767)
            val sR = (oR * 32767f).roundToInt().coerceIn(-32768, 32767)
            outBytes[pos++] = (sL and 0xFF).toByte()
            outBytes[pos++] = ((sL shr 8) and 0xFF).toByte()
            outBytes[pos++] = (sR and 0xFF).toByte()
            outBytes[pos++] = ((sR shr 8) and 0xFF).toByte()
        }
        return if (frameCount > 0) sqrt(sumSq / frameCount).toFloat() else 0f
    }

    fun encodeCtrl(obj: JSONObject): ByteArray {
        val payload = obj.toString().toByteArray(Charsets.UTF_8)
        val out = ByteArray(4 + payload.size)
        out[0] = 0x4C; out[1] = 0x58; out[2] = 0x53; out[3] = 0x46 // LXSF
        System.arraycopy(payload, 0, out, 4, payload.size)
        return out
    }

    fun decodeCtrl(data: ByteArray, length: Int): JSONObject? {
        if (length < 6) return null
        if (data[0] != 0x4C.toByte() || data[1] != 0x58.toByte() || data[2] != 0x53.toByte() || data[3] != 0x46.toByte()) return null
        return runCatching { JSONObject(String(data, 4, length - 4, Charsets.UTF_8)) }.getOrNull()
    }

    data class PcmPacket(
        val sessionHash: Int,
        val seq: Int,
        val playAtMasterMs: Double,
        val sampleRate: Int,
        val channels: Int,
        val flags: Int,
        val pcm: ByteArray,
    )

    fun writePcmHeader(
        packet: ByteArray,
        sessionHash: Int,
        seq: Int,
        playAtMasterMs: Double,
        sampleRate: Int,
        channels: Int,
        flags: Int,
    ) {
        val bb = ByteBuffer.wrap(packet, 0, PCM_HEADER_BYTES).order(ByteOrder.LITTLE_ENDIAN)
        bb.put(0x4C).put(0x58).put(0x50).put(0x41) // LXPA
        bb.putInt(sessionHash)
        bb.putInt(seq)
        bb.putDouble(playAtMasterMs)
        bb.putShort(sampleRate.coerceIn(8000, 65535).toShort())
        bb.put((if (channels == 1) 1 else 2).toByte())
        bb.put((flags and 0xFF).toByte())
    }

    fun decodePcm(data: ByteArray, length: Int): PcmPacket? {
        if (length <= PCM_HEADER_BYTES) return null
        if (data[0] != 0x4C.toByte() || data[1] != 0x58.toByte() || data[2] != 0x50.toByte() || data[3] != 0x41.toByte()) return null
        val bb = ByteBuffer.wrap(data, 0, PCM_HEADER_BYTES).order(ByteOrder.LITTLE_ENDIAN)
        bb.position(4)
        val sessionHash = bb.int
        val seq = bb.int
        val playAtMasterMs = bb.double
        val sampleRate = bb.short.toInt() and 0xFFFF
        val channels = if (bb.get().toInt() == 1) 1 else 2
        val flags = bb.get().toInt() and 0xFF
        val pcm = data.copyOfRange(PCM_HEADER_BYTES, length)
        return PcmPacket(sessionHash, seq, playAtMasterMs, sampleRate, channels, flags, pcm)
    }

    fun generateChirpFloat(sampleRate: Int = DEFAULT_SAMPLE_RATE, kind: String = "calibrate"): FloatArray {
        val fs = sampleRate.coerceAtLeast(8000)
        if (kind == "locate") {
            val dur = 0.24
            val len = (fs * dur).toInt()
            return FloatArray(len) { i ->
                val t = i.toDouble() / fs
                val env = sin(PI * minOf(1.0, t / 0.015)) * kotlin.math.exp(-t * 14.0)
                val tone = sin(2.0 * PI * 880.0 * t) * 0.65 + sin(2.0 * PI * 1318.5 * t) * 0.35
                (tone * env * 0.62).toFloat()
            }
        }
        val dur = 0.09
        val len = (fs * dur).toInt()
        val f0 = 1200.0
        val f1 = 3600.0
        val k = (f1 - f0) / dur
        return FloatArray(len) { i ->
            val t = i.toDouble() / fs
            val win = 0.5 * (1.0 - cos(2.0 * PI * i / (len - 1).coerceAtLeast(1)))
            val phase = 2.0 * PI * (f0 * t + 0.5 * k * t * t)
            (sin(phase) * win * 0.75).toFloat()
        }
    }

    data class ChirpDetection(val offsetMs: Double, val snr: Double, val peakRms: Double, val score: Double)

    fun detectChirpArrival(recording: FloatArray, sampleRate: Int = DEFAULT_SAMPLE_RATE, step: Int = 4): ChirpDetection {
        val fs = sampleRate.coerceAtLeast(8000)
        val tplFull = generateChirpFloat(fs, "calibrate")
        val s = step.coerceAtLeast(1)
        val tplLen = tplFull.size / s
        val recLen = recording.size / s
        if (tplLen < 16 || recLen <= tplLen + 8) return ChirpDetection(0.0, 0.0, 0.0, 0.0)
        val tpl = FloatArray(tplLen)
        var tplEnergy = 0.0
        for (i in 0 until tplLen) {
            val v = tplFull[i * s]
            tpl[i] = v
            tplEnergy += v * v
        }
        val tplNorm = sqrt(tplEnergy).coerceAtLeast(1e-6)
        val rec = FloatArray(recLen) { recording[it * s] }
        var bestScore = 0.0
        var bestIdx = 0
        var sumScore = 0.0
        var count = 0
        var bestEnergy = 0.0
        for (i in 0..(recLen - tplLen)) {
            var dot = 0.0
            var segEnergy = 0.0
            for (j in 0 until tplLen) {
                val rv = rec[i + j]
                dot += rv * tpl[j]
                segEnergy += rv * rv
            }
            val score = abs(dot) / (tplNorm * (sqrt(segEnergy) + 1e-5))
            sumScore += score
            count++
            if (score > bestScore) {
                bestScore = score
                bestIdx = i
                bestEnergy = segEnergy
            }
        }
        val avg = if (count > 0) sumScore / count else 0.001
        val snr = bestScore / maxOf(0.01, avg)
        val offsetMs = (bestIdx * s.toDouble() / fs) * 1000.0
        val peakRms = sqrt(bestEnergy / tplLen)
        return ChirpDetection(offsetMs, snr, peakRms, bestScore)
    }

    data class ProbeCheckResult(val ok: Boolean, val correlation: Double, val snrDb: Double, val rms: Double)

    /** Generate a deterministic quadrature 1000Hz stereo Int16LE probe (L=sin, R=cos) for silent pre-play quality verification. */
    fun generateProbePcmInt16(frameCount: Int = PCM_PACKET_FRAMES, sampleRate: Int = DEFAULT_SAMPLE_RATE, seq: Int = 0): ByteArray {
        val frames = frameCount.coerceAtLeast(16)
        val fs = sampleRate.coerceAtLeast(8000)
        val baseIdx = (seq and 0xFFFF) * frames
        val amp = 0.45
        val out = ByteArray(frames * 4)
        for (i in 0 until frames) {
            val phase = (2.0 * PI * 1000.0 * (baseIdx + i)) / fs
            val sL = (sin(phase) * amp * 32767.0).roundToInt().coerceIn(-32768, 32767)
            val sR = (cos(phase) * amp * 32767.0).roundToInt().coerceIn(-32768, 32767)
            val off = i * 4
            out[off] = (sL and 0xFF).toByte()
            out[off + 1] = ((sL shr 8) and 0xFF).toByte()
            out[off + 2] = (sR and 0xFF).toByte()
            out[off + 3] = ((sR shr 8) and 0xFF).toByte()
        }
        return out
    }

    /** Verify a received silent probe packet for exact 48kHz stereo PCM fidelity & zero static/corruption. */
    fun verifyProbePcmInt16(pcmBytes: ByteArray, sampleRate: Int, channels: Int, seq: Int = 0): ProbeCheckResult {
        if (sampleRate != DEFAULT_SAMPLE_RATE || channels != 2 || pcmBytes.size != PCM_PACKET_FRAMES * 4) {
            return ProbeCheckResult(false, 0.0, -99.0, 0.0)
        }
        val frames = PCM_PACKET_FRAMES
        val baseIdx = (seq and 0xFFFF) * frames
        val amp = 0.45
        var dot = 0.0
        var sigEnergy = 0.0
        var expEnergy = 0.0
        var errEnergy = 0.0
        var maxAbs = 0.0
        for (i in 0 until frames) {
            val off = i * 4
            val lLo = pcmBytes[off].toInt() and 0xFF
            val lHi = pcmBytes[off + 1].toInt() shl 8
            val rLo = pcmBytes[off + 2].toInt() and 0xFF
            val rHi = pcmBytes[off + 3].toInt() shl 8
            val l = (lHi or lLo).toShort().toDouble() / 32768.0
            val r = (rHi or rLo).toShort().toDouble() / 32768.0
            val phase = (2.0 * PI * 1000.0 * (baseIdx + i)) / DEFAULT_SAMPLE_RATE
            val eL = sin(phase) * amp
            val eR = cos(phase) * amp
            dot += l * eL + r * eR
            sigEnergy += l * l + r * r
            expEnergy += eL * eL + eR * eR
            val dL = l - eL
            val dR = r - eR
            errEnergy += dL * dL + dR * dR
            val aL = abs(l)
            val aR = abs(r)
            if (aL > maxAbs) maxAbs = aL
            if (aR > maxAbs) maxAbs = aR
        }
        val correlation = dot / (sqrt(sigEnergy * expEnergy) + 1e-9)
        val snrDb = 10.0 * kotlin.math.log10((expEnergy + 1e-9) / (errEnergy + 1e-9))
        val rms = sqrt(sigEnergy / (frames * 2.0))
        val ok = correlation >= 0.96 && snrDb >= 24.0 && rms in 0.25..0.45 && maxAbs <= 0.92
        return ProbeCheckResult(ok, correlation, snrDb, rms)
    }
}
