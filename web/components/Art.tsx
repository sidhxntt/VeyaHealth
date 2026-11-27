"use client";
// The app's own art for the web: a still picture (the Home cards' 3D shapes, the sleeping figure) or one of its
// Lottie files (Medicine, Vitals, Cycling, Watch), as the app shows them with LottieArt. A Lottie loads only when it
// first comes near the screen, plays while it's on screen and pauses off it; under reduced motion it shows its
// first frame, still, as the app does.

import { useEffect, useRef } from "react";

type Props = { src: string; className?: string };

export default function Art({ src, className }: Props) {
  const box = useRef<HTMLSpanElement>(null);
  const lottie = src.endsWith(".json");

  useEffect(() => {
    const el = box.current;
    if (!lottie || !el) return;
    let anim: { play: () => void; pause: () => void; goToAndStop: (f: number, isFrame?: boolean) => void; destroy: () => void } | null = null;
    let gone = false;
    let seen = false;
    let visible = false;
    const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

    const load = async () => {
      const [{ default: player }, data] = await Promise.all([
        import("lottie-web/build/player/lottie_light"),
        fetch(src).then((r) => r.json()),
      ]);
      if (gone) return;
      anim = player.loadAnimation({
        container: el,
        renderer: "svg",
        loop: true,
        autoplay: false,
        animationData: data,
        rendererSettings: { preserveAspectRatio: "xMidYMid meet" },
      });
      if (still) anim.goToAndStop(0, true);
      else if (visible) anim.play();
    };

    const io = new IntersectionObserver(
      ([e]) => {
        visible = e.isIntersecting;
        if (visible && !seen) {
          seen = true;
          void load();
        }
        if (!anim || still) return;
        if (visible) anim.play();
        else anim.pause();
      },
      { rootMargin: "200px" },
    );
    io.observe(el);
    return () => {
      gone = true;
      io.disconnect();
      anim?.destroy();
    };
  }, [src, lottie]);

  return (
    <span ref={box} className={className} aria-hidden="true">
      {!lottie && <img src={src} alt="" loading="lazy" draggable={false} />}
    </span>
  );
}
