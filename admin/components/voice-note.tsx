'use client';

import { useState } from 'react';
import { cx } from '@/components/kit';
import { requireClient } from '@/lib/settings';

/**
 * A voice note inside a conversation.
 *
 * The file lives in the private `chat-voice` bucket, so it cannot be fetched
 * without a signed URL, and only a party can mint one — the storage policy asks
 * the same question the message policy does. The URL is short-lived and made
 * when somebody presses play, not when the page loads.
 */
export function VoiceNote({
  path,
  duration,
  tone = 'light',
}: {
  path: string;
  duration: number | null;
  /** On the brand-coloured bubble the label has to be white. */
  tone?: 'light' | 'onBrand';
}) {
  const [url, setUrl] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [retried, setRetried] = useState(false);

  const label = duration ? `رسالة صوتية · ${formatDuration(duration)}` : 'رسالة صوتية';

  const open = async () => {
    setBusy(true);
    setError(null);
    try {
      const sb = requireClient();
      const { data, error: signError } = await sb.storage.from('chat-voice').createSignedUrl(path, 300);
      if (signError) throw new Error(signError.message);
      if (!data?.signedUrl) throw new Error('مفيش رابط للتشغيل');
      setUrl(data.signedUrl);
    } catch (err) {
      setError(err instanceof Error ? `مش قادر يفتح الرسالة: ${err.message}` : 'مش قادر يفتح الرسالة.');
    } finally {
      setBusy(false);
    }
  };

  if (url) {
    return (
      <audio
        controls
        autoPlay
        src={url}
        className="mt-1 w-56 max-w-full"
        aria-label={label}
        // The link lasts five minutes from the press. A recording left open
        // longer than that dies mid-play, and a dead player reads as a broken
        // recording. Mint a fresh link once and try again before saying so.
        onError={() => {
          if (retried) {
            setError('التسجيل مش بيتحمّل دلوقتي — جرّب تاني بعد شوية.');
            return;
          }
          setRetried(true);
          setUrl(null);
          void open();
        }}
      />
    );
  }

  return (
    <div className="flex flex-col gap-1">
      <button
        type="button"
        onClick={() => void open()}
        disabled={busy}
        className={cx(
          'flex items-center gap-2 rounded-pill border px-3 py-1.5 text-xs',
          tone === 'onBrand'
            ? 'border-white/40 text-white'
            : 'border-line text-ink hover:border-brand',
          busy && 'opacity-60',
        )}
      >
        <span aria-hidden>▶</span>
        {busy ? 'بيفتح…' : label}
      </button>
      {error ? (
        <span className="text-2xs text-danger">
          {error}
        </span>
      ) : null}
    </div>
  );
}

function formatDuration(seconds: number): string {
  const whole = Math.max(0, Math.round(seconds));
  const minutes = Math.floor(whole / 60);
  const rest = whole % 60;
  return `${minutes}:${rest.toString().padStart(2, '0')}`;
}
