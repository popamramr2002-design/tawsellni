'use client';

import { useCallback, useEffect, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { Badge, Empty, Notice, PageHead, date } from '@/components/ui';

type Post = {
  id: string;
  author_id: string | null;
  author_name: string;
  author_role: string;
  title: string;
  body: string;
  image_url: string | null;
  pinned: boolean;
  published: boolean;
  created_at: string;
};

type Comment = {
  id: string;
  post_id: string;
  author_name: string;
  author_role: string;
  body: string;
  created_at: string;
};

export default function NewsPage() {
  const [posts, setPosts] = useState<Post[]>([]);
  const [comments, setComments] = useState<Record<string, Comment[]>>({});
  const [title, setTitle] = useState('');
  const [body, setBody] = useState('');
  const [imageUrl, setImageUrl] = useState('');
  const [pinned, setPinned] = useState(false);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    const { data, error } = await sb
      .from('posts')
      .select('id, author_id, author_name, author_role, title, body, image_url, pinned, published, created_at')
      .order('pinned', { ascending: false })
      .order('created_at', { ascending: false })
      .limit(200);
    if (error) {
      setMessage({
        tone: 'error',
        text: 'تعذّر تحميل المنشورات. تأكد من تطبيق الترحيل 0019_news_feed.sql.',
      });
    } else {
      setPosts((data ?? []) as Post[]);
    }
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const publish = async () => {
    if (title.trim().length < 3 || body.trim().length < 3) {
      setMessage({ tone: 'error', text: 'اكتب عنوانًا ونصًا واضحين قبل النشر.' });
      return;
    }
    const sb = getSupabase();
    if (!sb) return;
    setBusy(true);
    const { data: auth } = await sb.auth.getUser();
    const { data: written, error } = await sb
      .from('posts')
      .insert({
        author_id: auth.user?.id ?? null,
        author_name: 'إدارة عمهم',
        author_role: 'admin',
        title: title.trim(),
        body: body.trim(),
        image_url: imageUrl.trim() || null,
        pinned,
        published: true,
      })
      .select('id');
    setBusy(false);
    if (!error && !wrote(written)) {
      setMessage({ tone: 'error', text: `تعذّر نشر المنشور: ${NOT_WRITTEN}` });
      return;
    }
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر نشر المنشور: ${error.message}` });
      return;
    }
    setTitle('');
    setBody('');
    setImageUrl('');
    setPinned(false);
    setMessage({ tone: 'ok', text: 'تم نشر المنشور — يظهر فورًا في تبويب آخر الأخبار.' });
    void load();
  };

  const togglePost = async (post: Post, field: 'published' | 'pinned') => {
    const sb = getSupabase();
    if (!sb) return;
    const { data: written, error } = await sb
      .from('posts')
      .update({ [field]: !post[field] })
      .eq('id', post.id)
      .select('id');
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر تحديث المنشور: ${error.message}` });
      return;
    }
    if (!wrote(written)) {
      setMessage({ tone: 'error', text: `تعذّر تحديث المنشور: ${NOT_WRITTEN}` });
      return;
    }
    void load();
  };

  const remove = async (post: Post) => {
    if (!window.confirm('حذف المنشور وكل تعليقاته؟')) return;
    const sb = getSupabase();
    if (!sb) return;
    const { data: written, error } = await sb.from('posts').delete().eq('id', post.id).select('id');
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر حذف المنشور: ${error.message}` });
      return;
    }
    if (!wrote(written)) {
      setMessage({ tone: 'error', text: `تعذّر حذف المنشور: ${NOT_WRITTEN}` });
      return;
    }
    setMessage({ tone: 'ok', text: 'تم حذف المنشور.' });
    void load();
  };

  const loadComments = async (postId: string) => {
    const sb = getSupabase();
    if (!sb) return;
    const { data, error } = await sb
      .from('post_comments')
      .select('id, post_id, author_name, author_role, body, created_at')
      .eq('post_id', postId)
      .order('created_at');
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر تحميل التعليقات: ${error.message}` });
      return;
    }
    setComments((prev) => ({ ...prev, [postId]: (data ?? []) as Comment[] }));
  };

  return (
    <>
      <PageHead
        title="آخر الأخبار"
        subtitle="منشورات تظهر للعملاء والكباتن داخل التطبيق، مع إعجاب وتعليقات من الطرفين."
      />
      {message ? (
        <Notice tone={message.tone === 'ok' ? 'ok' : 'error'}>{message.text}</Notice>
      ) : null}

      <div className="card">
        <h2 style={{ fontSize: 'var(--fs-md)', marginTop: 0 }}>منشور جديد</h2>
        <div className="field">
          <label>العنوان</label>
          <input value={title} onChange={(e) => setTitle(e.target.value)} placeholder="مثال: مكافآت الكباتن هذا الأسبوع" />
        </div>
        <div className="field">
          <label>النص</label>
          <textarea
            rows={5}
            value={body}
            onChange={(e) => setBody(e.target.value)}
            placeholder="تفاصيل الخبر أو العرض…"
          />
        </div>
        <div className="field">
          <label>رابط صورة (اختياري)</label>
          <input dir="ltr" value={imageUrl} onChange={(e) => setImageUrl(e.target.value)} placeholder="https://…" />
        </div>
        <label style={{ display: 'flex', gap: 8, alignItems: 'center', fontSize: 'var(--fs-sm)', marginBottom: 12 }}>
          <input type="checkbox" checked={pinned} onChange={(e) => setPinned(e.target.checked)} />
          تثبيت المنشور في الأعلى
        </label>
        <button onClick={() => void publish()} disabled={busy}>
          {busy ? 'جارٍ النشر…' : 'نشر'}
        </button>
      </div>

      <div className="card" style={{ marginTop: 14 }}>
        <h3>المنشورات ({posts.length})</h3>
        {loading ? (
          <Empty>جارٍ التحميل…</Empty>
        ) : posts.length === 0 ? (
          <Empty>لا توجد منشورات بعد.</Empty>
        ) : (
          <div style={{ display: 'grid', gap: 12 }}>
            {posts.map((post) => (
              <div key={post.id} style={{ border: '1px solid var(--line, var(--border))', borderRadius: 10, padding: 12 }}>
                <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', alignItems: 'center' }}>
                  <strong>{post.title}</strong>
                  <Badge tone={post.published ? 'ok' : 'warn'}>
                    {post.published ? 'منشور' : 'مسودة'}
                  </Badge>
                  {post.pinned ? <Badge tone="warn">مثبّت</Badge> : null}
                  <span style={{ marginInlineStart: 'auto', fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
                    {date(post.created_at)}
                  </span>
                </div>
                <p style={{ fontSize: 'var(--fs-sm)', color: 'var(--muted)', whiteSpace: 'pre-wrap' }}>{post.body}</p>
                {post.image_url ? (
                  <a href={post.image_url} target="_blank" rel="noreferrer" style={{ fontSize: 'var(--fs-xs)' }}>
                    صورة المنشور
                  </a>
                ) : null}
                <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap', marginTop: 10 }}>
                  <button className="ghost" onClick={() => void togglePost(post, 'published')}>
                    {post.published ? 'إلغاء النشر' : 'نشر'}
                  </button>
                  <button className="ghost" onClick={() => void togglePost(post, 'pinned')}>
                    {post.pinned ? 'إلغاء التثبيت' : 'تثبيت'}
                  </button>
                  <button className="ghost" onClick={() => void loadComments(post.id)}>
                    عرض التعليقات
                  </button>
                  <button className="ghost" onClick={() => void remove(post)}>
                    حذف
                  </button>
                </div>
                {comments[post.id] ? (
                  <div style={{ marginTop: 10, background: 'var(--surface)', borderRadius: 8, padding: 10 }}>
                    {comments[post.id].length === 0 ? (
                      <div style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>لا توجد تعليقات.</div>
                    ) : (
                      comments[post.id].map((comment) => (
                        <div key={comment.id} style={{ fontSize: 'var(--fs-xs)', marginBottom: 6 }}>
                          <strong>{comment.author_name}</strong>{' '}
                          <span style={{ color: 'var(--muted)' }}>
                            ({comment.author_role === 'captain' ? 'كابتن' : 'عميل'})
                          </span>
                          : {comment.body}
                        </div>
                      ))
                    )}
                  </div>
                ) : null}
              </div>
            ))}
          </div>
        )}
      </div>
    </>
  );
}
