import React, { useEffect, useRef, useState } from 'react';
import { motion } from 'framer-motion';
import {
    MONET_PORTRAIT_FADE_MS,
    pushMonetPortraitLayer,
    settleMonetPortraitLayers,
    type MonetPortraitLayer,
} from './monetPortraitCrossfade';

// src/components/visualizer/monet/MonetPortraitImage.tsx

type MonetPortraitImageProps = {
    src?: string | null;
    /** Crossfade length in milliseconds. */
    fadeMs?: number;
};

/**
 * Hands the cover over in place instead of replacing it.
 *
 * The frame used to swap the image node the moment a new URL arrived, so it stood empty for as
 * long as that URL took to reach the screen - the flash at a track change, and a long one whenever
 * the cover resolved from the network rather than the cache. Here the URL is decoded off-screen
 * first and only then stacked over the cover already showing, which means the frame is never empty
 * and a URL that never decodes at all (a revoked blob, the failure this component was originally
 * written for) leaves the previous cover up rather than punching a hole.
 */
function unwrapProxyCoverUrl(raw: string): string {
    try {
        const parsed = new URL(raw, typeof location !== 'undefined' ? location.href : 'http://localhost');
        if (parsed.pathname === '/api/cover') {
            const inner = parsed.searchParams.get('url');
            if (inner && /^https?:\/\//i.test(inner)) return inner;
        }
    } catch {
        // ignore invalid URL
    }
    return '';
}

const MonetPortraitImage: React.FC<MonetPortraitImageProps> = ({ src, fadeMs = MONET_PORTRAIT_FADE_MS }) => {
    const [layers, setLayers] = useState<MonetPortraitLayer[]>([]);
    const layerKeyRef = useRef(0);

    useEffect(() => {
        if (!src) {
            return undefined;
        }
        let cancelled = false;
        let committed = false;
        const commitSrc = (finalSrc: string) => {
            if (cancelled || committed || !finalSrc) return;
            committed = true;
            layerKeyRef.current += 1;
            const key = `monet-portrait-${layerKeyRef.current}`;
            setLayers(current => pushMonetPortraitLayer(current, finalSrc, key));
        };

        const directFallback = unwrapProxyCoverUrl(src);
        const loader = new Image();
        loader.decoding = 'async';
        loader.onload = () => commitSrc(src);
        loader.onerror = () => {
            if (cancelled || committed) return;
            if (directFallback && directFallback !== src) {
                const fb = new Image();
                fb.decoding = 'async';
                fb.onload = () => commitSrc(directFallback);
                fb.onerror = () => commitSrc(directFallback);
                fb.src = directFallback;
            } else {
                commitSrc(src);
            }
        };
        loader.src = src;
        if (loader.complete && loader.naturalWidth > 0) {
            commitSrc(src);
        } else if (typeof loader.decode === 'function') {
            // Decode off-screen when supported, but never swallow decode rejections silently:
            // fall back to onload / direct URL so track switches always update the right cover promptly.
            loader.decode().then(
                () => commitSrc(src),
                () => {
                    if (!cancelled && !committed && loader.complete && loader.naturalWidth > 0) {
                        commitSrc(src);
                    }
                },
            );
        }

        return () => {
            cancelled = true;
        };
    }, [src]);

    // Armed against the top layer only. A cover that arrives mid-fade pushes a new top and re-arms
    // this, so the whole stack is dropped in one go once that last cover is opaque - no layer is
    // ever removed while something below it is still visible through it.
    const settlingKey = layers.length > 1 ? layers[layers.length - 1].key : null;
    useEffect(() => {
        if (!settlingKey) {
            return undefined;
        }
        const timer = window.setTimeout(
            () => setLayers(current => settleMonetPortraitLayers(current, settlingKey)),
            fadeMs,
        );
        return () => window.clearTimeout(timer);
    }, [fadeMs, settlingKey]);

    // A song with no cover at all fades the stack out and keeps it, so the next cover has something
    // to fade in over instead of appearing against the bare frame.
    const targetOpacity = src ? 1 : 0;

    return (
        <div className="relative h-full w-full">
            {layers.map(layer => (
                <motion.img
                    key={layer.key}
                    src={layer.src}
                    initial={{ opacity: 0 }}
                    animate={{ opacity: targetOpacity }}
                    transition={{ duration: fadeMs / 1000, ease: 'easeInOut' }}
                    decoding="async"
                    alt=""
                    className="absolute inset-0 h-full w-full object-cover"
                    draggable={false}
                    data-monet-portrait-image
                    onError={(event) => {
                        const img = event.currentTarget;
                        const direct = unwrapProxyCoverUrl(layer.src);
                        if (direct && img.dataset.fallbackApplied !== '1') {
                            img.dataset.fallbackApplied = '1';
                            img.src = direct;
                        }
                    }}
                />
            ))}
        </div>
    );
};

export default MonetPortraitImage;
