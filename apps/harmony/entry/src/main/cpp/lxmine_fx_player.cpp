#include <algorithm>
#include <atomic>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <cstring>
#include <deque>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <unistd.h>
#include <vector>

#include <hilog/log.h>
#include <multimedia/player_framework/native_avbuffer.h>
#include <multimedia/player_framework/native_avcodec_audiocodec.h>
#include <multimedia/player_framework/native_avcodec_base.h>
#include <multimedia/player_framework/native_avdemuxer.h>
#include <multimedia/player_framework/native_averrors.h>
#include <multimedia/player_framework/native_avformat.h>
#include <multimedia/player_framework/native_avsource.h>
#include <napi/native_api.h>
#include <ohaudio/native_audiorenderer.h>
#include <ohaudio/native_audiostreambuilder.h>

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x0000
#define LOG_TAG "LxMineFx"

namespace {

constexpr double kPi = 3.14159265358979323846;

struct FxParams {
    bool eqActive = false;
    double bands[5] = {0, 0, 0, 0, 0};
    double bassBoost = 0.0;
    bool spatial = false;
    int reverbMode = 0; // 0=none, 1=small, 2=hall
    uint32_t version = 1;
};

struct Biquad {
    double b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0;
    double z1L = 0.0, z2L = 0.0;
    double z1R = 0.0, z2R = 0.0;

    void setIdentity() {
        b0 = 1.0; b1 = 0.0; b2 = 0.0; a1 = 0.0; a2 = 0.0;
    }

    void resetState() {
        z1L = z2L = z1R = z2R = 0.0;
    }

    void verifyFinite() {
        if (!std::isfinite(b0) || !std::isfinite(b1) || !std::isfinite(b2) ||
            !std::isfinite(a1) || !std::isfinite(a2)) {
            setIdentity();
            resetState();
        }
    }

    void setLowShelf(double fs, double freq, double gainDb, double q = 0.75) {
        double safeFs = std::max(8000.0, fs);
        double safeGain = std::isfinite(gainDb) ? std::clamp(gainDb, -15.0, 15.0) : 0.0;
        if (std::abs(safeGain) < 0.05) { setIdentity(); return; }
        double a = std::pow(10.0, safeGain / 40.0);
        double w0 = 2.0 * kPi * std::clamp(freq, 20.0, safeFs * 0.45) / safeFs;
        double cw = std::cos(w0), sw = std::sin(w0);
        double alpha = sw / (2.0 * std::max(0.1, q));
        double twoSqrtAAlpha = 2.0 * std::sqrt(a) * alpha;
        double a0 = (a + 1.0) + (a - 1.0) * cw + twoSqrtAAlpha;
        if (!std::isfinite(a0) || std::abs(a0) < 1e-9) { setIdentity(); return; }
        b0 = (a * ((a + 1.0) - (a - 1.0) * cw + twoSqrtAAlpha)) / a0;
        b1 = (2.0 * a * ((a - 1.0) - (a + 1.0) * cw)) / a0;
        b2 = (a * ((a + 1.0) - (a - 1.0) * cw - twoSqrtAAlpha)) / a0;
        a1 = (-2.0 * ((a - 1.0) + (a + 1.0) * cw)) / a0;
        a2 = ((a + 1.0) + (a - 1.0) * cw - twoSqrtAAlpha) / a0;
        verifyFinite();
    }

    void setHighShelf(double fs, double freq, double gainDb, double q = 0.75) {
        double safeFs = std::max(8000.0, fs);
        double safeGain = std::isfinite(gainDb) ? std::clamp(gainDb, -15.0, 15.0) : 0.0;
        if (std::abs(safeGain) < 0.05) { setIdentity(); return; }
        double a = std::pow(10.0, safeGain / 40.0);
        double w0 = 2.0 * kPi * std::clamp(freq, 20.0, safeFs * 0.45) / safeFs;
        double cw = std::cos(w0), sw = std::sin(w0);
        double alpha = sw / (2.0 * std::max(0.1, q));
        double twoSqrtAAlpha = 2.0 * std::sqrt(a) * alpha;
        double a0 = (a + 1.0) - (a - 1.0) * cw + twoSqrtAAlpha;
        if (!std::isfinite(a0) || std::abs(a0) < 1e-9) { setIdentity(); return; }
        b0 = (a * ((a + 1.0) + (a - 1.0) * cw + twoSqrtAAlpha)) / a0;
        b1 = (-2.0 * a * ((a - 1.0) + (a + 1.0) * cw)) / a0;
        b2 = (a * ((a + 1.0) + (a - 1.0) * cw - twoSqrtAAlpha)) / a0;
        a1 = (2.0 * ((a - 1.0) - (a + 1.0) * cw)) / a0;
        a2 = ((a + 1.0) - (a - 1.0) * cw - twoSqrtAAlpha) / a0;
        verifyFinite();
    }

    void setPeaking(double fs, double freq, double gainDb, double q = 1.0) {
        double safeFs = std::max(8000.0, fs);
        double safeGain = std::isfinite(gainDb) ? std::clamp(gainDb, -15.0, 15.0) : 0.0;
        if (std::abs(safeGain) < 0.05) { setIdentity(); return; }
        double a = std::pow(10.0, safeGain / 40.0);
        double w0 = 2.0 * kPi * std::clamp(freq, 20.0, safeFs * 0.45) / safeFs;
        double cw = std::cos(w0), sw = std::sin(w0);
        double alpha = sw / (2.0 * std::max(0.1, q));
        double a0 = 1.0 + alpha / a;
        if (!std::isfinite(a0) || std::abs(a0) < 1e-9) { setIdentity(); return; }
        b0 = (1.0 + alpha * a) / a0;
        b1 = (-2.0 * cw) / a0;
        b2 = (1.0 - alpha * a) / a0;
        a1 = (-2.0 * cw) / a0;
        a2 = (1.0 - alpha / a) / a0;
        verifyFinite();
    }

    inline double processL(double x) {
        double sx = std::isfinite(x) ? x : 0.0;
        double y = b0 * sx + z1L;
        double nz1 = b1 * sx - a1 * y + z2L;
        double nz2 = b2 * sx - a2 * y;
        if (!std::isfinite(y) || !std::isfinite(nz1) || !std::isfinite(nz2)) {
            z1L = z2L = 0.0;
            return sx;
        }
        z1L = nz1; z2L = nz2;
        return y;
    }

    inline double processR(double x) {
        double sx = std::isfinite(x) ? x : 0.0;
        double y = b0 * sx + z1R;
        double nz1 = b1 * sx - a1 * y + z2R;
        double nz2 = b2 * sx - a2 * y;
        if (!std::isfinite(y) || !std::isfinite(nz1) || !std::isfinite(nz2)) {
            z1R = z2R = 0.0;
            return sx;
        }
        z1R = nz1; z2R = nz2;
        return y;
    }
};

struct CombFilter {
    std::vector<float> buf;
    size_t idx = 0;
    float lp = 0.0f;

    void init(size_t size) {
        buf.assign(std::max<size_t>(16, size), 0.0f);
        idx = 0; lp = 0.0f;
    }

    void reset() {
        std::fill(buf.begin(), buf.end(), 0.0f);
        idx = 0; lp = 0.0f;
    }

    inline float process(float in, float feedback, float damp) {
        float out = std::isfinite(buf[idx]) ? buf[idx] : 0.0f;
        float sinVal = std::isfinite(in) ? in : 0.0f;
        float nextLp = out * (1.0f - damp) + lp * damp;
        lp = std::isfinite(nextLp) ? nextLp : 0.0f;
        float nextBuf = sinVal + lp * feedback;
        buf[idx] = std::isfinite(nextBuf) ? std::clamp(nextBuf, -4.0f, 4.0f) : 0.0f;
        if (++idx >= buf.size()) idx = 0;
        return out;
    }
};

struct AllpassFilter {
    std::vector<float> buf;
    size_t idx = 0;

    void init(size_t size) {
        buf.assign(std::max<size_t>(8, size), 0.0f);
        idx = 0;
    }

    void reset() {
        std::fill(buf.begin(), buf.end(), 0.0f);
        idx = 0;
    }

    inline float process(float in) {
        float b = std::isfinite(buf[idx]) ? buf[idx] : 0.0f;
        float sinVal = std::isfinite(in) ? in : 0.0f;
        float out = -sinVal + b;
        float nextBuf = sinVal + b * 0.5f;
        buf[idx] = std::isfinite(nextBuf) ? std::clamp(nextBuf, -4.0f, 4.0f) : 0.0f;
        if (++idx >= buf.size()) idx = 0;
        return std::isfinite(out) ? out : 0.0f;
    }
};

inline float softClip(float x, float knee = 0.78f, float ceiling = 0.96f) {
    if (!std::isfinite(x)) return 0.0f;
    float ax = std::abs(x);
    if (ax <= knee) return x;
    float span = ceiling - knee;
    float y = knee + span * std::tanh((ax - knee) / span);
    if (!std::isfinite(y)) return 0.0f;
    return x < 0.0f ? -y : y;
}

class FxDspEngine {
public:
    void configure(int sampleRate) {
        fs_ = std::max(8000, sampleRate);
        double scale = static_cast<double>(fs_) / 44100.0;
        haasLenL_ = std::max<size_t>(32, static_cast<size_t>(fs_ * 0.015));
        haasLenR_ = std::max<size_t>(48, static_cast<size_t>(fs_ * 0.022));
        haasDelayL_.assign(haasLenL_, 0.0f);
        haasDelayR_.assign(haasLenR_, 0.0f);
        haasIdxL_ = haasIdxR_ = 0;
        hpPrevInL_ = hpPrevOutL_ = hpPrevInR_ = hpPrevOutR_ = 0.0f;
        double rc = 1.0 / (2.0 * kPi * 260.0);
        double dt = 1.0 / static_cast<double>(fs_);
        hpAlpha_ = static_cast<float>(std::clamp(rc / (rc + dt), 0.80, 0.99));

        const int baseL[4] = {1116, 1188, 1277, 1356};
        const int baseR[4] = {1139, 1211, 1300, 1379};
        for (int i = 0; i < 4; ++i) {
            combsL_[i].init(static_cast<size_t>(baseL[i] * scale));
            combsR_[i].init(static_cast<size_t>(baseR[i] * scale));
        }
        allpassL_[0].init(static_cast<size_t>(556 * scale));
        allpassL_[1].init(static_cast<size_t>(441 * scale));
        allpassR_[0].init(static_cast<size_t>(579 * scale));
        allpassR_[1].init(static_cast<size_t>(464 * scale));
        for (auto& b : eqBands_) b.resetState();
        appliedVersion_ = 0;
    }

    void resetStates() {
        for (auto& b : eqBands_) b.resetState();
        std::fill(haasDelayL_.begin(), haasDelayL_.end(), 0.0f);
        std::fill(haasDelayR_.begin(), haasDelayR_.end(), 0.0f);
        haasIdxL_ = haasIdxR_ = 0;
        hpPrevInL_ = hpPrevOutL_ = hpPrevInR_ = hpPrevOutR_ = 0.0f;
        for (int i = 0; i < 4; ++i) { combsL_[i].reset(); combsR_[i].reset(); }
        for (int i = 0; i < 2; ++i) { allpassL_[i].reset(); allpassR_[i].reset(); }
    }

    void syncIfNeeded(const FxParams& p) {
        if (p.version == appliedVersion_) return;
        appliedVersion_ = p.version;
        double fs = static_cast<double>(fs_);
        double b0 = std::clamp(p.bands[0] + p.bassBoost * 0.35, -14.0, 14.0);
        double b1 = std::clamp(p.bands[1], -14.0, 14.0);
        double b2 = std::clamp(p.bands[2], -14.0, 14.0);
        double b3 = std::clamp(p.bands[3], -14.0, 14.0);
        double b4 = std::clamp(p.bands[4], -14.0, 14.0);

        eqActive_ = p.eqActive && (
            std::abs(b0) > 0.05 || std::abs(b1) > 0.05 || std::abs(b2) > 0.05 ||
            std::abs(b3) > 0.05 || std::abs(b4) > 0.05
        );
        eqBands_[0].setLowShelf(fs, 90.0, b0, 0.75);
        eqBands_[1].setPeaking(fs, 240.0, b1, 0.90);
        eqBands_[2].setPeaking(fs, 910.0, b2, 1.00);
        eqBands_[3].setPeaking(fs, 3600.0, b3, 1.05);
        eqBands_[4].setHighShelf(fs, 11500.0, b4, 0.75);

        double maxPos = eqActive_ ? std::max({0.0, b0, b1, b2, b3, b4}) : 0.0;
        headroom_ = std::pow(10.0, -std::min(3.6, maxPos * 0.30) / 20.0);

        float prevHaas = haasWet_;
        float prevRev = reverbWet_;
        stereoWidth_ = p.spatial ? 1.76f : 1.0f;
        haasWet_ = p.spatial ? 0.28f : 0.0f;
        if (prevHaas <= 0.001f && haasWet_ > 0.001f) {
            std::fill(haasDelayL_.begin(), haasDelayL_.end(), 0.0f);
            std::fill(haasDelayR_.begin(), haasDelayR_.end(), 0.0f);
            haasIdxL_ = haasIdxR_ = 0;
            hpPrevInL_ = hpPrevOutL_ = hpPrevInR_ = hpPrevOutR_ = 0.0f;
        }
        if (p.reverbMode == 2) {
            reverbWet_ = 0.28f; reverbFb_ = 0.83f; reverbDamp_ = 0.26f;
        } else if (p.reverbMode == 1) {
            reverbWet_ = 0.18f; reverbFb_ = 0.68f; reverbDamp_ = 0.42f;
        } else if (p.spatial) {
            reverbWet_ = 0.10f; reverbFb_ = 0.58f; reverbDamp_ = 0.45f;
        } else {
            reverbWet_ = 0.0f;
        }
        if (prevRev <= 0.001f && reverbWet_ > 0.001f) {
            for (int i = 0; i < 4; ++i) { combsL_[i].reset(); combsR_[i].reset(); }
            for (int i = 0; i < 2; ++i) { allpassL_[i].reset(); allpassR_[i].reset(); }
        }
    }

    void processStereoToS16(const float* inInterleaved, int16_t* outInterleaved, size_t frames, float volume) {
        const bool passthrough = !eqActive_ && stereoWidth_ <= 1.01f && haasWet_ <= 0.001f && reverbWet_ <= 0.001f;
        if (passthrough) {
            for (size_t i = 0; i < frames * 2; ++i) {
                float v = std::clamp(inInterleaved[i] * volume, -1.0f, 1.0f);
                outInterleaved[i] = static_cast<int16_t>(std::lrintf(v * 32767.0f));
            }
            return;
        }
        for (size_t i = 0; i < frames; ++i) {
            double l = inInterleaved[i * 2];
            double r = inInterleaved[i * 2 + 1];
            if (eqActive_) {
                l *= headroom_;
                r *= headroom_;
                for (int b = 0; b < 5; ++b) {
                    l = eqBands_[b].processL(l);
                    r = eqBands_[b].processR(r);
                }
            }
            float lf = static_cast<float>(l);
            float rf = static_cast<float>(r);

            if (stereoWidth_ > 1.01f || haasWet_ > 0.001f) {
                float mid = (lf + rf) * 0.5f;
                float side = (lf - rf) * 0.5f * stereoWidth_;
                float wl = mid + side;
                float wr = mid - side;
                if (haasWet_ > 0.001f && !haasDelayL_.empty() && !haasDelayR_.empty()) {
                    float rawHpL = hpAlpha_ * (hpPrevOutL_ + lf - hpPrevInL_);
                    float hpL = std::isfinite(rawHpL) ? std::clamp(rawHpL, -4.0f, 4.0f) : 0.0f;
                    hpPrevInL_ = std::isfinite(lf) ? lf : 0.0f;
                    hpPrevOutL_ = hpL;
                    float rawHpR = hpAlpha_ * (hpPrevOutR_ + rf - hpPrevInR_);
                    float hpR = std::isfinite(rawHpR) ? std::clamp(rawHpR, -4.0f, 4.0f) : 0.0f;
                    hpPrevInR_ = std::isfinite(rf) ? rf : 0.0f;
                    hpPrevOutR_ = hpR;

                    float dL = std::isfinite(haasDelayL_[haasIdxL_]) ? haasDelayL_[haasIdxL_] : 0.0f;
                    haasDelayL_[haasIdxL_] = hpL;
                    if (++haasIdxL_ >= haasLenL_) haasIdxL_ = 0;

                    float dR = std::isfinite(haasDelayR_[haasIdxR_]) ? haasDelayR_[haasIdxR_] : 0.0f;
                    haasDelayR_[haasIdxR_] = hpR;
                    if (++haasIdxR_ >= haasLenR_) haasIdxR_ = 0;

                    wl += dR * haasWet_ - dL * (haasWet_ * 0.25f);
                    wr += dL * haasWet_ - dR * (haasWet_ * 0.25f);
                }
                lf = wl * 0.90f;
                rf = wr * 0.90f;
            }

            if (reverbWet_ > 0.001f) {
                float mono = (lf + rf) * 0.32f;
                float accL = 0.0f, accR = 0.0f;
                for (int c = 0; c < 4; ++c) {
                    accL += combsL_[c].process(mono, reverbFb_, reverbDamp_);
                    accR += combsR_[c].process(mono, reverbFb_, reverbDamp_);
                }
                accL = allpassL_[1].process(allpassL_[0].process(accL * 0.25f));
                accR = allpassR_[1].process(allpassR_[0].process(accR * 0.25f));
                float dry = 1.0f - reverbWet_ * 0.45f;
                lf = lf * dry + accL * reverbWet_;
                rf = rf * dry + accR * reverbWet_;
            }

            lf = softClip(lf) * volume;
            rf = softClip(rf) * volume;
            outInterleaved[i * 2] = static_cast<int16_t>(std::lrintf(std::clamp(lf, -1.0f, 1.0f) * 32767.0f));
            outInterleaved[i * 2 + 1] = static_cast<int16_t>(std::lrintf(std::clamp(rf, -1.0f, 1.0f) * 32767.0f));
        }
    }

private:
    int fs_ = 44100;
    uint32_t appliedVersion_ = 0;
    bool eqActive_ = false;
    double headroom_ = 1.0;
    Biquad eqBands_[5];
    float stereoWidth_ = 1.0f;
    float haasWet_ = 0.0f;
    float reverbWet_ = 0.0f;
    float reverbFb_ = 0.72f;
    float reverbDamp_ = 0.35f;
    std::vector<float> haasDelayL_;
    std::vector<float> haasDelayR_;
    size_t haasLenL_ = 660;
    size_t haasLenR_ = 970;
    size_t haasIdxL_ = 0;
    size_t haasIdxR_ = 0;
    float hpPrevInL_ = 0.0f, hpPrevOutL_ = 0.0f;
    float hpPrevInR_ = 0.0f, hpPrevOutR_ = 0.0f;
    float hpAlpha_ = 0.96f;
    CombFilter combsL_[4];
    CombFilter combsR_[4];
    AllpassFilter allpassL_[2];
    AllpassFilter allpassR_[2];
};

// Bounded stereo float ring buffer guarded by lightweight mutex
class StereoRingBuffer {
public:
    explicit StereoRingBuffer(size_t capacityFrames = 131072)
        : cap_(capacityFrames), data_(capacityFrames * 2, 0.0f) {}

    void clear() {
        std::lock_guard<std::mutex> lk(mu_);
        readPos_ = writePos_ = count_ = 0;
    }

    size_t sizeFrames() const {
        std::lock_guard<std::mutex> lk(mu_);
        return count_;
    }

    size_t freeFrames() const {
        std::lock_guard<std::mutex> lk(mu_);
        return cap_ - count_;
    }

    size_t push(const float* src, size_t frames) {
        std::lock_guard<std::mutex> lk(mu_);
        size_t n = std::min(frames, cap_ - count_);
        if (n == 0) return 0;
        size_t first = std::min(n, cap_ - writePos_);
        std::memcpy(&data_[writePos_ * 2], src, first * 2 * sizeof(float));
        if (n > first) {
            std::memcpy(&data_[0], src + first * 2, (n - first) * 2 * sizeof(float));
        }
        writePos_ = (writePos_ + n) % cap_;
        count_ += n;
        return n;
    }

    size_t pop(float* dst, size_t frames) {
        std::lock_guard<std::mutex> lk(mu_);
        size_t n = std::min(frames, count_);
        if (n == 0) return 0;
        size_t first = std::min(n, cap_ - readPos_);
        std::memcpy(dst, &data_[readPos_ * 2], first * 2 * sizeof(float));
        if (n > first) {
            std::memcpy(dst + first * 2, &data_[0], (n - first) * 2 * sizeof(float));
        }
        readPos_ = (readPos_ + n) % cap_;
        count_ -= n;
        return n;
    }

private:
    mutable std::mutex mu_;
    size_t cap_;
    std::vector<float> data_;
    size_t readPos_ = 0;
    size_t writePos_ = 0;
    size_t count_ = 0;
};

struct InputSlot {
    uint32_t index;
    OH_AVBuffer* buffer;
};

// Shared FX params & master volume (persist across songs)
std::mutex gFxMutex;
FxParams gFxParams;
std::atomic<float> gMasterVolume{1.0f};

struct PlaySession {
    bool useFd = false;
    std::string uri;
    int fd = -1;
    int64_t fdOffset = 0;
    int64_t fdSize = 0;
    int64_t startMs = 0;
    bool autoPlay = true;

    std::atomic<bool> stopRequested{false};
    std::atomic<bool> paused{false};
    std::atomic<bool> demuxEos{false};
    std::atomic<bool> decodeEos{false};
    std::atomic<bool> codecError{false};
    std::atomic<bool> interrupted{false};
    std::atomic<bool> needResumeRenderer{false};
    std::atomic<bool> needPauseRenderer{false};
    std::atomic<bool> mutedByInterrupt{false};
    std::atomic<float> duckGain{1.0f};
    std::atomic<int64_t> pendingSeekMs{-1};

    std::atomic<int32_t> sampleRate{44100};
    std::atomic<int32_t> channels{2};
    std::atomic<int32_t> sampleFormat{SAMPLE_S16LE};
    std::atomic<int64_t> durationMs{0};
    std::atomic<int64_t> basePosMs{0};
    std::atomic<int64_t> renderedFrames{0};
    std::atomic<bool> ptsAnchored{false};

    std::mutex stateMu;
    std::string state = "loading";
    std::string error;

    std::mutex inMu;
    std::condition_variable inCv;
    std::deque<InputSlot> inSlots;

    StereoRingBuffer ring{131072};
    FxDspEngine dsp;
    std::vector<float> renderScratch;

    OH_AVSource* source = nullptr;
    OH_AVDemuxer* demuxer = nullptr;
    OH_AVCodec* codec = nullptr;
    OH_AudioRenderer* renderer = nullptr;
    std::mutex rendererMu;
    bool rendererStarted = false;

    std::thread worker;

    void setState(const std::string& st, const std::string& err = "") {
        std::lock_guard<std::mutex> lk(stateMu);
        state = st;
        if (!err.empty()) error = err;
    }

    int64_t currentPositionMs() const {
        int32_t sr = std::max(8000, sampleRate.load());
        int64_t playedMs = (renderedFrames.load() * 1000LL) / sr;
        int64_t pos = basePosMs.load() + playedMs;
        int64_t dur = durationMs.load();
        if (dur > 0 && pos > dur) pos = dur;
        return std::max<int64_t>(0, pos);
    }

    void updateSampleMetaFromFormat(OH_AVFormat* fmt) {
        if (!fmt) return;
        int32_t sr = 0, ch = 0, sf = -1;
        if (OH_AVFormat_GetIntValue(fmt, OH_MD_KEY_AUD_SAMPLE_RATE, &sr) && sr >= 8000 && sr <= 384000) {
            sampleRate.store(sr);
        }
        if (OH_AVFormat_GetIntValue(fmt, OH_MD_KEY_AUD_CHANNEL_COUNT, &ch) && ch >= 1 && ch <= 8) {
            channels.store(ch);
        }
        if (OH_AVFormat_GetIntValue(fmt, OH_MD_KEY_AUDIO_SAMPLE_FORMAT, &sf) && sf >= 0) {
            sampleFormat.store(sf);
        }
    }

    static void OnCodecError(OH_AVCodec* codec, int32_t errorCode, void* userData) {
        auto* s = static_cast<PlaySession*>(userData);
        if (!s || s->stopRequested.load()) return;
        OH_LOG_ERROR(LOG_APP, "AudioCodec error code=%{public}d", errorCode);
        s->codecError.store(true);
        s->setState("error", "音频解码失败");
        s->inCv.notify_all();
    }

    static void OnCodecStreamChanged(OH_AVCodec* codec, OH_AVFormat* format, void* userData) {
        auto* s = static_cast<PlaySession*>(userData);
        if (!s || !format) return;
        s->updateSampleMetaFromFormat(format);
    }

    static void OnNeedInputBuffer(OH_AVCodec* codec, uint32_t index, OH_AVBuffer* buffer, void* userData) {
        auto* s = static_cast<PlaySession*>(userData);
        if (!s || s->stopRequested.load() || !buffer) return;
        {
            std::lock_guard<std::mutex> lk(s->inMu);
            s->inSlots.push_back({index, buffer});
        }
        s->inCv.notify_one();
    }

    static void OnNewOutputBuffer(OH_AVCodec* codec, uint32_t index, OH_AVBuffer* buffer, void* userData) {
        auto* s = static_cast<PlaySession*>(userData);
        if (!s || !buffer) return;
        if (s->stopRequested.load()) {
            OH_AudioCodec_FreeOutputBuffer(codec, index);
            return;
        }
        OH_AVCodecBufferAttr attr{};
        if (OH_AVBuffer_GetBufferAttr(buffer, &attr) != AV_ERR_OK) {
            OH_AudioCodec_FreeOutputBuffer(codec, index);
            return;
        }
        if (attr.flags & AVCODEC_BUFFER_FLAGS_EOS) {
            s->decodeEos.store(true);
            OH_AudioCodec_FreeOutputBuffer(codec, index);
            s->inCv.notify_all();
            return;
        }
        uint8_t* addr = OH_AVBuffer_GetAddr(buffer);
        if (s->stopRequested.load() || !addr || attr.size <= 0) {
            OH_AudioCodec_FreeOutputBuffer(codec, index);
            return;
        }
        {
            if (!s->ptsAnchored.exchange(true) && attr.pts >= 0) {
                int64_t ptsMs = attr.pts / 1000LL;
                if (s->startMs <= 200 || std::abs(ptsMs - s->startMs) < 15000) {
                    s->basePosMs.store(ptsMs);
                    s->renderedFrames.store(0);
                }
            }
            const uint8_t* bytes = addr + std::max(0, attr.offset);
            const int32_t len = attr.size;
            const int32_t ch = std::max(1, s->channels.load());
            const int32_t sf = s->sampleFormat.load();

            std::vector<float> tmp;
            auto convertInterleaved = [&](int bps, auto readOne) {
                size_t frames = static_cast<size_t>(len) / static_cast<size_t>(bps * ch);
                tmp.resize(frames * 2);
                for (size_t f = 0; f < frames; ++f) {
                    const uint8_t* base = bytes + f * bps * ch;
                    float l = readOne(base);
                    float r = ch >= 2 ? readOne(base + bps) : l;
                    tmp[f * 2] = l;
                    tmp[f * 2 + 1] = r;
                }
            };
            auto convertPlanar = [&](int bps, auto readOne) {
                size_t frames = static_cast<size_t>(len) / static_cast<size_t>(bps * ch);
                size_t planeBytes = frames * bps;
                tmp.resize(frames * 2);
                for (size_t f = 0; f < frames; ++f) {
                    float l = readOne(bytes + f * bps);
                    float r = ch >= 2 ? readOne(bytes + planeBytes + f * bps) : l;
                    tmp[f * 2] = l;
                    tmp[f * 2 + 1] = r;
                }
            };

            auto readS16 = [](const uint8_t* p) -> float {
                int16_t v; std::memcpy(&v, p, 2);
                return static_cast<float>(v) / 32768.0f;
            };
            auto readS24 = [](const uint8_t* p) -> float {
                int32_t v = (static_cast<int32_t>(p[0])) |
                            (static_cast<int32_t>(p[1]) << 8) |
                            (static_cast<int32_t>(static_cast<int8_t>(p[2])) << 16);
                return static_cast<float>(v) / 8388608.0f;
            };
            auto readS32 = [](const uint8_t* p) -> float {
                int32_t v; std::memcpy(&v, p, 4);
                return static_cast<float>(static_cast<double>(v) / 2147483648.0);
            };
            auto readF32 = [](const uint8_t* p) -> float {
                float v; std::memcpy(&v, p, 4);
                return std::isfinite(v) ? std::clamp(v, -4.0f, 4.0f) : 0.0f;
            };
            auto readU8 = [](const uint8_t* p) -> float {
                return (static_cast<float>(p[0]) - 128.0f) / 128.0f;
            };

            switch (sf) {
                case SAMPLE_S24LE: convertInterleaved(3, readS24); break;
                case SAMPLE_S32LE: convertInterleaved(4, readS32); break;
                case SAMPLE_F32LE: convertInterleaved(4, readF32); break;
                case SAMPLE_U8:    convertInterleaved(1, readU8); break;
                case SAMPLE_S16P:  convertPlanar(2, readS16); break;
                case SAMPLE_S24P:  convertPlanar(3, readS24); break;
                case SAMPLE_S32P:  convertPlanar(4, readS32); break;
                case SAMPLE_F32P:  convertPlanar(4, readF32); break;
                case SAMPLE_U8P:   convertPlanar(1, readU8); break;
                case SAMPLE_S16LE:
                default:           convertInterleaved(2, readS16); break;
            }

            size_t totalFrames = tmp.size() / 2;
            size_t pushed = 0;
            while (pushed < totalFrames && !s->stopRequested.load() && s->pendingSeekMs.load() < 0) {
                size_t n = s->ring.push(tmp.data() + pushed * 2, totalFrames - pushed);
                pushed += n;
                if (pushed < totalFrames) {
                    std::this_thread::sleep_for(std::chrono::milliseconds(4));
                }
            }
        }
        OH_AudioCodec_FreeOutputBuffer(codec, index);
    }

    static OH_AudioData_Callback_Result OnWriteData(
        OH_AudioRenderer* renderer, void* userData, void* audioData, int32_t audioDataSize
    ) {
        auto* s = static_cast<PlaySession*>(userData);
        if (!s || !audioData || audioDataSize <= 0) return AUDIO_DATA_CALLBACK_RESULT_INVALID;
        auto* out = static_cast<int16_t*>(audioData);
        size_t reqFrames = static_cast<size_t>(audioDataSize) / 4;
        if (reqFrames == 0) return AUDIO_DATA_CALLBACK_RESULT_VALID;

        if (s->stopRequested.load() || s->paused.load()) {
            std::memset(out, 0, reqFrames * 4);
            return AUDIO_DATA_CALLBACK_RESULT_VALID;
        }

        if (s->renderScratch.size() < reqFrames * 2) {
            s->renderScratch.resize(reqFrames * 2, 0.0f);
        }
        size_t got = s->ring.pop(s->renderScratch.data(), reqFrames);
        if (got < reqFrames) {
            std::memset(s->renderScratch.data() + got * 2, 0, (reqFrames - got) * 2 * sizeof(float));
        }

        FxParams fxSnapshot;
        {
            std::lock_guard<std::mutex> lk(gFxMutex);
            fxSnapshot = gFxParams;
        }
        s->dsp.syncIfNeeded(fxSnapshot);
        float vol = s->mutedByInterrupt.load()
            ? 0.0f
            : std::clamp(gMasterVolume.load() * s->duckGain.load(), 0.0f, 1.0f);
        s->dsp.processStereoToS16(s->renderScratch.data(), out, reqFrames, vol);

        if (got > 0) {
            s->renderedFrames.fetch_add(static_cast<int64_t>(got));
        } else if (s->decodeEos.load() && s->ring.sizeFrames() == 0) {
            s->setState("completed");
            s->inCv.notify_all();
        }
        return AUDIO_DATA_CALLBACK_RESULT_VALID;
    }

    static void OnInterrupt(
        OH_AudioRenderer* renderer, void* userData,
        OH_AudioInterrupt_ForceType type, OH_AudioInterrupt_Hint hint
    ) {
        auto* s = static_cast<PlaySession*>(userData);
        if (!s || s->stopRequested.load()) return;
        OH_LOG_INFO(LOG_APP, "NativeFx OnInterrupt type=%{public}d hint=%{public}d",
                    static_cast<int>(type), static_cast<int>(hint));
        if (hint == AUDIOSTREAM_INTERRUPT_HINT_PAUSE || hint == AUDIOSTREAM_INTERRUPT_HINT_STOP) {
            s->paused.store(true);
            s->interrupted.store(true);
            s->needResumeRenderer.store(false);
            if (type == AUDIOSTREAM_INTERRUPT_SHARE) {
                s->needPauseRenderer.store(true);
            }
            s->setState("paused");
            s->inCv.notify_all();
        } else if (hint == AUDIOSTREAM_INTERRUPT_HINT_RESUME) {
            s->duckGain.store(1.0f);
            s->mutedByInterrupt.store(false);
            if (s->interrupted.exchange(false) || s->paused.load()) {
                s->paused.store(false);
                s->needPauseRenderer.store(false);
                // 必须在非回调线程重新启动 OH_AudioRenderer（必要时重建），否则 HiCar/系统打断恢复后有进度无声音
                s->needResumeRenderer.store(true);
                s->inCv.notify_all();
            }
        } else if (hint == AUDIOSTREAM_INTERRUPT_HINT_DUCK) {
            s->duckGain.store(0.28f);
        } else if (hint == AUDIOSTREAM_INTERRUPT_HINT_UNDUCK) {
            s->duckGain.store(1.0f);
        } else if (hint == AUDIOSTREAM_INTERRUPT_HINT_MUTE) {
            s->mutedByInterrupt.store(true);
        } else if (hint == AUDIOSTREAM_INTERRUPT_HINT_UNMUTE) {
            s->mutedByInterrupt.store(false);
            if (!s->paused.load() && !s->interrupted.load()) {
                s->needResumeRenderer.store(true);
                s->inCv.notify_all();
            }
        }
    }

    static void OnOutputDeviceChange(
        OH_AudioRenderer* renderer, void* userData,
        OH_AudioStream_DeviceChangeReason reason
    ) {
        auto* s = static_cast<PlaySession*>(userData);
        if (!s || s->stopRequested.load()) return;
        OH_LOG_INFO(LOG_APP, "NativeFx OutputDeviceChange reason=%{public}d", static_cast<int>(reason));
        if (reason == REASON_OLD_DEVICE_UNAVAILABLE) {
            s->paused.store(true);
            s->interrupted.store(false);
            s->needPauseRenderer.store(true);
            s->setState("paused");
            s->inCv.notify_all();
        } else if (!s->paused.load() && !s->interrupted.load()) {
            // HiCar / 蓝牙 / 扬声器路由切换后核验渲染器仍在 RUNNING，防止静默卡住
            s->needResumeRenderer.store(true);
            s->inCv.notify_all();
        }
    }

    void pauseRenderer() {
        paused.store(true);
        interrupted.store(false);
        needResumeRenderer.store(false);
        needPauseRenderer.store(true);
        std::string cur;
        {
            std::lock_guard<std::mutex> slk(stateMu);
            cur = state;
        }
        if (cur == "playing" || cur == "loading") setState("paused");
        inCv.notify_all();
    }

    void resumeRenderer() {
        paused.store(false);
        interrupted.store(false);
        duckGain.store(1.0f);
        mutedByInterrupt.store(false);
        needPauseRenderer.store(false);
        needResumeRenderer.store(true);
        std::string cur;
        {
            std::lock_guard<std::mutex> slk(stateMu);
            cur = state;
        }
        if (cur == "paused") setState("playing");
        inCv.notify_all();
    }

    void run() {
        OH_AVFormat* sourceFmt = nullptr;
        OH_AVFormat* trackFmt = nullptr;
        OH_AudioStreamBuilder* builder = nullptr;

        auto cleanup = [&]() {
            {
                std::lock_guard<std::mutex> lk(rendererMu);
                if (renderer) {
                    OH_AudioRenderer_Stop(renderer);
                    OH_AudioRenderer_Release(renderer);
                    renderer = nullptr;
                    rendererStarted = false;
                }
            }
            if (builder) {
                OH_AudioStreamBuilder_Destroy(builder);
                builder = nullptr;
            }
            if (codec) {
                OH_AudioCodec_Stop(codec);
                OH_AudioCodec_Destroy(codec);
                codec = nullptr;
            }
            if (demuxer) {
                OH_AVDemuxer_Destroy(demuxer);
                demuxer = nullptr;
            }
            if (source) {
                OH_AVSource_Destroy(source);
                source = nullptr;
            }
            if (trackFmt) {
                OH_AVFormat_Destroy(trackFmt);
                trackFmt = nullptr;
            }
            if (sourceFmt) {
                OH_AVFormat_Destroy(sourceFmt);
                sourceFmt = nullptr;
            }
            if (useFd && fd >= 0) {
                ::close(fd);
                fd = -1;
            }
        };

        if (useFd) {
            source = OH_AVSource_CreateWithFD(fd, fdOffset, fdSize);
        } else {
            std::vector<char> uriBuf(uri.begin(), uri.end());
            uriBuf.push_back('\0');
            source = OH_AVSource_CreateWithURI(uriBuf.data());
        }
        if (!source || stopRequested.load()) {
            if (!stopRequested.load()) setState("error", "无法打开音频流");
            cleanup();
            return;
        }

        sourceFmt = OH_AVSource_GetSourceFormat(source);
        int32_t trackCount = 0;
        int64_t durUs = 0;
        if (sourceFmt) {
            OH_AVFormat_GetIntValue(sourceFmt, OH_MD_KEY_TRACK_COUNT, &trackCount);
            if (OH_AVFormat_GetLongValue(sourceFmt, OH_MD_KEY_DURATION, &durUs) && durUs > 0) {
                durationMs.store(durUs / 1000LL);
            }
        }

        int32_t audioTrackIdx = -1;
        const char* mime = nullptr;
        for (int32_t i = 0; i < trackCount; ++i) {
            OH_AVFormat* tf = OH_AVSource_GetTrackFormat(source, i);
            if (!tf) continue;
            int32_t tType = -1;
            OH_AVFormat_GetIntValue(tf, OH_MD_KEY_TRACK_TYPE, &tType);
            if (tType == MEDIA_TYPE_AUD) {
                audioTrackIdx = i;
                trackFmt = tf;
                OH_AVFormat_GetStringValue(tf, OH_MD_KEY_CODEC_MIME, &mime);
                updateSampleMetaFromFormat(tf);
                if (durationMs.load() <= 0) {
                    int64_t trackDurUs = 0;
                    if (OH_AVFormat_GetLongValue(tf, OH_MD_KEY_DURATION, &trackDurUs) && trackDurUs > 0) {
                        durationMs.store(trackDurUs / 1000LL);
                    }
                }
                break;
            }
            OH_AVFormat_Destroy(tf);
        }
        if (audioTrackIdx < 0 || !trackFmt || !mime || stopRequested.load()) {
            if (!stopRequested.load()) setState("error", "未检测到可用音轨");
            cleanup();
            return;
        }

        demuxer = OH_AVDemuxer_CreateWithSource(source);
        if (!demuxer || OH_AVDemuxer_SelectTrackByID(demuxer, static_cast<uint32_t>(audioTrackIdx)) != AV_ERR_OK) {
            if (!stopRequested.load()) setState("error", "解封装器初始化失败");
            cleanup();
            return;
        }

        if (startMs > 200) {
            OH_AVDemuxer_SeekToTime(demuxer, startMs, SEEK_MODE_CLOSEST_SYNC);
            basePosMs.store(startMs);
        }

        codec = OH_AudioCodec_CreateByMime(mime, false);
        if (!codec) {
            if (!stopRequested.load()) setState("error", std::string("不支持的音频编码：") + mime);
            cleanup();
            return;
        }

        OH_AVCodecCallback cb{
            OnCodecError,
            OnCodecStreamChanged,
            OnNeedInputBuffer,
            OnNewOutputBuffer
        };
        if (OH_AudioCodec_RegisterCallback(codec, cb, this) != AV_ERR_OK ||
            OH_AudioCodec_Configure(codec, trackFmt) != AV_ERR_OK ||
            OH_AudioCodec_Prepare(codec) != AV_ERR_OK ||
            OH_AudioCodec_Start(codec) != AV_ERR_OK) {
            if (!stopRequested.load()) setState("error", "音频解码器启动失败");
            cleanup();
            return;
        }

        auto createRendererLocked = [&](bool startNow) -> bool {
            if (renderer) {
                OH_AudioRenderer_Stop(renderer);
                OH_AudioRenderer_Release(renderer);
                renderer = nullptr;
                rendererStarted = false;
            }
            if (builder) {
                OH_AudioStreamBuilder_Destroy(builder);
                builder = nullptr;
            }
            int32_t sr = std::clamp(sampleRate.load(), 8000, 192000);
            sampleRate.store(sr);
            dsp.configure(sr);

            if (OH_AudioStreamBuilder_Create(&builder, AUDIOSTREAM_TYPE_RENDERER) != AUDIOSTREAM_SUCCESS) {
                return false;
            }
            OH_AudioStreamBuilder_SetSamplingRate(builder, sr);
            OH_AudioStreamBuilder_SetChannelCount(builder, 2);
            OH_AudioStreamBuilder_SetSampleFormat(builder, AUDIOSTREAM_SAMPLE_S16LE);
            OH_AudioStreamBuilder_SetRendererInfo(builder, AUDIOSTREAM_USAGE_MUSIC);
            OH_AudioStreamBuilder_SetRendererWriteDataCallback(builder, OnWriteData, this);
            OH_AudioStreamBuilder_SetRendererInterruptCallback(builder, OnInterrupt, this);
            OH_AudioStreamBuilder_SetRendererOutputDeviceChangeCallback(builder, OnOutputDeviceChange, this);
            if (OH_AudioStreamBuilder_GenerateRenderer(builder, &renderer) != AUDIOSTREAM_SUCCESS || !renderer) {
                return false;
            }
            if (startNow) {
                if (OH_AudioRenderer_Start(renderer) == AUDIOSTREAM_SUCCESS) {
                    rendererStarted = true;
                    setState("playing");
                } else {
                    return false;
                }
            } else {
                setState("paused");
            }
            return true;
        };

        auto ensureRendererReady = [&]() -> bool {
            std::lock_guard<std::mutex> lk(rendererMu);
            if (renderer) return true;
            if (OH_AVFormat* outDesc = OH_AudioCodec_GetOutputDescription(codec)) {
                updateSampleMetaFromFormat(outDesc);
                OH_AVFormat_Destroy(outDesc);
            }
            paused.store(!autoPlay);
            if (!createRendererLocked(autoPlay)) return false;
            OH_LOG_INFO(LOG_APP, "NativeFxPlayer started sr=%{public}d ch=%{public}d dur=%{public}lld",
                        sampleRate.load(), channels.load(), static_cast<long long>(durationMs.load()));
            return true;
        };

        auto ensureRendererRunningIfNeeded = [&]() {
            if (needPauseRenderer.exchange(false)) {
                std::lock_guard<std::mutex> lk(rendererMu);
                if (renderer) {
                    OH_AudioRenderer_Pause(renderer);
                }
            }
            if (needResumeRenderer.exchange(false)) {
                if (!paused.load() && !stopRequested.load()) {
                    std::lock_guard<std::mutex> lk(rendererMu);
                    if (renderer) {
                        OH_AudioStream_State st = AUDIOSTREAM_STATE_INVALID;
                        OH_AudioRenderer_GetCurrentState(renderer, &st);
                        if (st == AUDIOSTREAM_STATE_RUNNING) {
                            rendererStarted = true;
                            setState("playing");
                        } else if (OH_AudioRenderer_Start(renderer) == AUDIOSTREAM_SUCCESS) {
                            rendererStarted = true;
                            setState("playing");
                            OH_LOG_INFO(LOG_APP, "NativeFx resumed OH_AudioRenderer after interrupt (prev=%{public}d)",
                                        static_cast<int>(st));
                        } else {
                            OH_LOG_WARN(LOG_APP, "NativeFx Start failed (prev=%{public}d), recreating OH_AudioRenderer",
                                        static_cast<int>(st));
                            createRendererLocked(true);
                        }
                    }
                }
            }
        };

        auto lastWatchdogAt = std::chrono::steady_clock::now();

        while (!stopRequested.load() && !codecError.load()) {
            ensureRendererRunningIfNeeded();
            auto nowTp = std::chrono::steady_clock::now();
            if (nowTp - lastWatchdogAt >= std::chrono::milliseconds(450)) {
                lastWatchdogAt = nowTp;
                if (!paused.load() && !interrupted.load() && !stopRequested.load()) {
                    std::lock_guard<std::mutex> lk(rendererMu);
                    if (renderer) {
                        OH_AudioStream_State st = AUDIOSTREAM_STATE_INVALID;
                        if (OH_AudioRenderer_GetCurrentState(renderer, &st) == AUDIOSTREAM_SUCCESS &&
                            st != AUDIOSTREAM_STATE_RUNNING) {
                            OH_LOG_WARN(LOG_APP, "NativeFx watchdog restarting stalled renderer (state=%{public}d)",
                                        static_cast<int>(st));
                            if (OH_AudioRenderer_Start(renderer) != AUDIOSTREAM_SUCCESS) {
                                createRendererLocked(true);
                            } else {
                                rendererStarted = true;
                                setState("playing");
                            }
                        }
                    }
                }
            }
            // Handle pending seek
            int64_t seekTarget = pendingSeekMs.exchange(-1);
            if (seekTarget >= 0) {
                {
                    std::lock_guard<std::mutex> lk(inMu);
                    inSlots.clear();
                }
                ring.clear();
                dsp.resetStates();
                demuxEos.store(false);
                decodeEos.store(false);
                ptsAnchored.store(false);
                basePosMs.store(seekTarget);
                renderedFrames.store(0);
                OH_AudioCodec_Flush(codec);
                OH_AVDemuxer_SeekToTime(demuxer, seekTarget, SEEK_MODE_CLOSEST_SYNC);
                OH_AudioCodec_Start(codec);
                {
                    std::lock_guard<std::mutex> lk(rendererMu);
                    if (renderer) OH_AudioRenderer_Flush(renderer);
                }
            }

            // Create renderer once we have at least ~60ms decoded PCM (or EOS) so format is finalized
            if (!renderer && (ring.sizeFrames() >= 2048 || decodeEos.load())) {
                if (!ensureRendererReady()) {
                    if (!stopRequested.load()) setState("error", "音频输出设备初始化失败");
                    break;
                }
            }

            // Check completion
            {
                std::lock_guard<std::mutex> slk(stateMu);
                if (state == "completed") break;
            }

            // Backpressure: wait when ring buffer is > 60% full
            if (ring.freeFrames() < 24576 || demuxEos.load()) {
                std::unique_lock<std::mutex> lk(inMu);
                inCv.wait_for(lk, std::chrono::milliseconds(15));
                continue;
            }

            InputSlot slot{};
            bool hasSlot = false;
            {
                std::unique_lock<std::mutex> lk(inMu);
                if (inSlots.empty()) {
                    inCv.wait_for(lk, std::chrono::milliseconds(20));
                }
                if (!inSlots.empty()) {
                    slot = inSlots.front();
                    inSlots.pop_front();
                    hasSlot = true;
                }
            }
            if (!hasSlot || stopRequested.load()) continue;

            OH_AVErrCode rd = OH_AVDemuxer_ReadSampleBuffer(demuxer, static_cast<uint32_t>(audioTrackIdx), slot.buffer);
            if (rd != AV_ERR_OK) {
                OH_AVCodecBufferAttr eosAttr{};
                eosAttr.size = 0;
                eosAttr.offset = 0;
                eosAttr.pts = 0;
                eosAttr.flags = AVCODEC_BUFFER_FLAGS_EOS;
                OH_AVBuffer_SetBufferAttr(slot.buffer, &eosAttr);
                OH_AudioCodec_PushInputBuffer(codec, slot.index);
                demuxEos.store(true);
                continue;
            }
            OH_AVCodecBufferAttr attr{};
            OH_AVBuffer_GetBufferAttr(slot.buffer, &attr);
            if (attr.flags & AVCODEC_BUFFER_FLAGS_EOS) {
                demuxEos.store(true);
            }
            OH_AudioCodec_PushInputBuffer(codec, slot.index);
        }

        cleanup();
    }
};

std::mutex gSessionMutex;
std::shared_ptr<PlaySession> gSession;

void StopCurrentSessionLocked() {
    auto s = gSession;
    gSession.reset();
    if (s) {
        s->stopRequested.store(true);
        s->paused.store(true);
        s->inCv.notify_all();
        // 绝不在 ArkTS UI 主线程调用 worker.join()！
        // worker 可能正在 OH_AVSource_CreateWithURI / OH_AVDemuxer_ReadSampleBuffer 等待主线程上的 StageAudioProxy
        // 环回 socket 或慢网络响应，主线程 join 会直接触发循环死锁与 AppFreeze。
        // worker lambda 已按值持有 std::shared_ptr<PlaySession>，detach 后自行安全退出并执行 cleanup()。
        if (s->worker.joinable()) {
            s->worker.detach();
        }
    }
}

napi_value OpenUrl(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    size_t strLen = 0;
    napi_get_value_string_utf8(env, args[0], nullptr, 0, &strLen);
    std::string url(strLen, '\0');
    napi_get_value_string_utf8(env, args[0], url.data(), strLen + 1, &strLen);

    int64_t startMs = 0;
    bool autoPlay = true;
    if (argc >= 2) napi_get_value_int64(env, args[1], &startMs);
    if (argc >= 3) napi_get_value_bool(env, args[2], &autoPlay);

    {
        std::lock_guard<std::mutex> lk(gSessionMutex);
        StopCurrentSessionLocked();
        auto s = std::make_shared<PlaySession>();
        s->useFd = false;
        s->uri = url;
        s->startMs = std::max<int64_t>(0, startMs);
        s->basePosMs.store(s->startMs);
        s->autoPlay = autoPlay;
        gSession = s;
        s->worker = std::thread([s]() { s->run(); });
    }

    napi_value res;
    napi_get_boolean(env, true, &res);
    return res;
}

napi_value OpenFd(napi_env env, napi_callback_info info) {
    size_t argc = 5;
    napi_value args[5];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    int32_t fd = -1;
    int64_t offset = 0, size = 0, startMs = 0;
    bool autoPlay = true;
    if (argc >= 1) napi_get_value_int32(env, args[0], &fd);
    if (argc >= 2) napi_get_value_int64(env, args[1], &offset);
    if (argc >= 3) napi_get_value_int64(env, args[2], &size);
    if (argc >= 4) napi_get_value_int64(env, args[3], &startMs);
    if (argc >= 5) napi_get_value_bool(env, args[4], &autoPlay);

    {
        std::lock_guard<std::mutex> lk(gSessionMutex);
        StopCurrentSessionLocked();
        auto s = std::make_shared<PlaySession>();
        s->useFd = true;
        s->fd = (fd >= 0) ? ::dup(fd) : -1;
        s->fdOffset = std::max<int64_t>(0, offset);
        s->fdSize = std::max<int64_t>(0, size);
        s->startMs = std::max<int64_t>(0, startMs);
        s->basePosMs.store(s->startMs);
        s->autoPlay = autoPlay;
        gSession = s;
        s->worker = std::thread([s]() { s->run(); });
    }

    napi_value res;
    napi_get_boolean(env, true, &res);
    return res;
}

napi_value Pause(napi_env env, napi_callback_info info) {
    std::lock_guard<std::mutex> lk(gSessionMutex);
    if (gSession) gSession->pauseRenderer();
    return nullptr;
}

napi_value Resume(napi_env env, napi_callback_info info) {
    std::lock_guard<std::mutex> lk(gSessionMutex);
    if (gSession) gSession->resumeRenderer();
    return nullptr;
}

napi_value Seek(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int64_t posMs = 0;
    if (argc >= 1) napi_get_value_int64(env, args[0], &posMs);
    std::lock_guard<std::mutex> lk(gSessionMutex);
    if (gSession) {
        gSession->pendingSeekMs.store(std::max<int64_t>(0, posMs));
        gSession->inCv.notify_all();
    }
    return nullptr;
}

napi_value Stop(napi_env env, napi_callback_info info) {
    std::lock_guard<std::mutex> lk(gSessionMutex);
    StopCurrentSessionLocked();
    return nullptr;
}

napi_value SetVolume(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    double v = 1.0;
    if (argc >= 1) napi_get_value_double(env, args[0], &v);
    gMasterVolume.store(static_cast<float>(std::clamp(v, 0.0, 1.0)));
    return nullptr;
}

napi_value SetFx(napi_env env, napi_callback_info info) {
    size_t argc = 9;
    napi_value args[9];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 9) return nullptr;

    bool eqActive = false, spatial = false;
    double b[5] = {0, 0, 0, 0, 0};
    double bassBoost = 0.0;
    int32_t reverbMode = 0;

    napi_get_value_bool(env, args[0], &eqActive);
    for (int i = 0; i < 5; ++i) napi_get_value_double(env, args[1 + i], &b[i]);
    napi_get_value_double(env, args[6], &bassBoost);
    napi_get_value_bool(env, args[7], &spatial);
    napi_get_value_int32(env, args[8], &reverbMode);

    std::lock_guard<std::mutex> lk(gFxMutex);
    gFxParams.eqActive = eqActive;
    for (int i = 0; i < 5; ++i) gFxParams.bands[i] = b[i];
    gFxParams.bassBoost = bassBoost;
    gFxParams.spatial = spatial;
    gFxParams.reverbMode = std::clamp(reverbMode, 0, 2);
    gFxParams.version++;
    return nullptr;
}

napi_value GetStatus(napi_env env, napi_callback_info info) {
    std::string st = "idle", err;
    int64_t pos = 0, dur = 0;
    int32_t sr = 44100, ch = 2;
    bool intr = false;
    {
        std::lock_guard<std::mutex> lk(gSessionMutex);
        if (gSession) {
            {
                std::lock_guard<std::mutex> slk(gSession->stateMu);
                st = gSession->state;
                err = gSession->error;
            }
            pos = gSession->currentPositionMs();
            dur = gSession->durationMs.load();
            sr = gSession->sampleRate.load();
            ch = gSession->channels.load();
            intr = gSession->interrupted.load();
        }
    }
    napi_value obj;
    napi_create_object(env, &obj);
    auto setStr = [&](const char* k, const std::string& v) {
        napi_value nv; napi_create_string_utf8(env, v.c_str(), v.size(), &nv);
        napi_set_named_property(env, obj, k, nv);
    };
    auto setI64 = [&](const char* k, int64_t v) {
        napi_value nv; napi_create_int64(env, v, &nv);
        napi_set_named_property(env, obj, k, nv);
    };
    auto setBool = [&](const char* k, bool v) {
        napi_value nv; napi_get_boolean(env, v, &nv);
        napi_set_named_property(env, obj, k, nv);
    };
    setStr("state", st);
    setI64("positionMs", pos);
    setI64("durationMs", dur);
    setI64("sampleRate", sr);
    setI64("channels", ch);
    setStr("error", err);
    setBool("interrupted", intr);
    return obj;
}

napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor desc[] = {
        {"openUrl", nullptr, OpenUrl, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"openFd", nullptr, OpenFd, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"pause", nullptr, Pause, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"resume", nullptr, Resume, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"seek", nullptr, Seek, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"stop", nullptr, Stop, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setVolume", nullptr, SetVolume, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setFx", nullptr, SetFx, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getStatus", nullptr, GetStatus, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}

napi_module gModule = {
    1,
    0,
    nullptr,
    Init,
    "lxmine_fx_player",
    nullptr,
    {nullptr},
};

} // namespace

extern "C" __attribute__((constructor)) void RegisterLxMineFxPlayerModule(void) {
    napi_module_register(&gModule);
}
