import { useState, useEffect, useCallback } from 'react';

// قائمة بلاغات المحتوى — الطرف البشري من بند App Store رقم 1.2.
//
// الوعد المعلن للمستخدم في التطبيق وفي شروط الاستخدام أن كل بلاغ يُراجع خلال
// ٢٤ ساعة، وهذي الشاشة هي ما يجعل الوعد قابلاً للتنفيذ: البلاغات الأقدم
// أولاً، ومعها عدّاد يقول كم واحد تجاوز المهلة.
//
// البطاقة التي يبلّغ عنها عدة أشخاص تختفي من البحث تلقائياً قبل أن يصل أحد
// إلى هنا؛ "رفض البلاغ" هو الطريق الوحيد لإرجاعها.

const STATUS_LABELS = {
  new: 'جديد',
  reviewed: 'قيد المراجعة',
  actioned: 'تم التصرف',
  dismissed: 'مرفوض',
};

const TARGET_LABELS = {
  professional: 'بطاقة مهنية',
  review: 'تعليق تقييم',
  business: 'نشاط تجاري',
};

const FILTERS = [
  { id: 'new', label: 'الجديدة' },
  { id: 'all', label: 'الكل' },
  { id: 'actioned', label: 'تم التصرف' },
  { id: 'dismissed', label: 'المرفوضة' },
];

function hoursSince(iso) {
  if (!iso) return 0;
  return Math.floor((Date.now() - new Date(iso).getTime()) / 3_600_000);
}

export default function ReportsPanel({ authedFetch }) {
  const [reports, setReports] = useState(null); // null = جاري التحميل
  const [summary, setSummary] = useState(null);
  const [filter, setFilter] = useState('new');
  const [busyId, setBusyId] = useState(null);

  const load = useCallback(async () => {
    const [listRes, summaryRes] = await Promise.all([
      authedFetch(`/owner/reports?status=${filter}`),
      authedFetch('/owner/reports/summary'),
    ]);
    if (!listRes) return;
    const data = await listRes.json();
    setReports(data.reports || []);
    if (summaryRes) setSummary(await summaryRes.json());
  }, [authedFetch, filter]);

  useEffect(() => {
    load();
  }, [load]);

  async function resolve(id, decision) {
    const resolution = window.prompt(
      decision === 'actioned'
        ? 'وش التصرف؟ (ينحفظ مع البلاغ)'
        : 'ليش ما فيه مخالفة؟ (يُحفظ مع البلاغ)',
      '',
    );
    // إلغاء المربّع يعني تراجعاً، لا قراراً بلا سبب.
    if (resolution === null) return;

    setBusyId(id);
    await authedFetch(`/owner/reports/${id}`, {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ decision, resolution }),
    });
    setBusyId(null);
    load();
  }

  return (
    <div className="owner-wide-card">
      <h1 style={{ fontSize: 17 }}>بلاغات المحتوى</h1>
      <p className="subtitle">
        بلاغات من مستخدمي التطبيق على بطاقات مهنية أو تعليقات. الوعد المعلن: مراجعة خلال ٢٤ ساعة.
      </p>

      {summary && (
        <p className="note" style={{ color: summary.overdue > 0 ? '#B3261E' : undefined }}>
          {summary.open} بلاغ بانتظار المراجعة
          {summary.overdue > 0 && ` — منها ${summary.overdue} تجاوز ${summary.slaHours} ساعة`}
        </p>
      )}

      <div style={{ display: 'flex', gap: 8, margin: '12px 0' }}>
        {FILTERS.map((f) => (
          <button
            key={f.id}
            className={filter === f.id ? '' : 'secondary'}
            onClick={() => {
              setReports(null);
              setFilter(f.id);
            }}
          >
            {f.label}
          </button>
        ))}
      </div>

      {reports === null && <p className="note">جاري التحميل...</p>}
      {reports && reports.length === 0 && <p className="note">ما فيه بلاغات بهذي القائمة.</p>}

      {reports && reports.length > 0 && (
        <table>
          <thead>
            <tr>
              <th>النوع</th>
              <th>السبب</th>
              <th>المحتوى وقت البلاغ</th>
              <th>المُبلِّغ</th>
              <th>منذ</th>
              <th>الحالة</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            {reports.map((r) => {
              const age = hoursSince(r.createdAt);
              const overdue = r.status === 'new' && age >= 24;
              return (
                <tr key={r.id} style={overdue ? { background: '#FDECEA' } : undefined}>
                  <td>{TARGET_LABELS[r.targetType] || r.targetType}</td>
                  <td>{r.reasonLabel}</td>
                  <td style={{ maxWidth: 320, whiteSpace: 'pre-wrap', fontSize: 13 }}>
                    {r.snapshot || '—'}
                    {r.note && (
                      <div style={{ marginTop: 6, color: '#6E7883' }}>
                        <strong>ملاحظة المُبلِّغ:</strong> {r.note}
                      </div>
                    )}
                  </td>
                  <td>{r.reporter ? r.reporter.name : 'غير مسجّل'}</td>
                  <td style={overdue ? { color: '#B3261E', fontWeight: 700 } : undefined}>{age} ساعة</td>
                  <td>
                    {STATUS_LABELS[r.status] || r.status}
                    {r.resolution && (
                      <div style={{ fontSize: 12, color: '#6E7883' }}>{r.resolution}</div>
                    )}
                  </td>
                  <td className="actions" style={{ width: 'auto' }}>
                    {(r.status === 'new' || r.status === 'reviewed') && (
                      <>
                        <button disabled={busyId === r.id} onClick={() => resolve(r.id, 'actioned')}>
                          مخالف — أوقف
                        </button>
                        <button
                          className="secondary"
                          disabled={busyId === r.id}
                          onClick={() => resolve(r.id, 'dismissed')}
                        >
                          لا مخالفة
                        </button>
                      </>
                    )}
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      )}
    </div>
  );
}
