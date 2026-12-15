import React, { useState, useEffect } from 'react';
import { View, Alert, Switch, Linking } from 'react-native';
import { Screen, Txt, Btn, Card, Chip, Chips, Field, Row, Banner, Loading, SectionTitle } from '../ui';
import { useTheme } from '../theme';
import { useApp } from '../store';

const Head = SectionTitle;

export function AdminTools({ navigation }) {
  const {
    settings, updateSetting, users, jobOf, featuredRequests, reviewFeatured, jobs, reviewJob, audit, adminStats,
    ads, saveAd, toggleAd, deleteAd, reports, resolveReport, setSuspended,
    adminMembers, approveMember, removeMember, adminUnfeature, adminCronStatus, fixCron,
  } = useApp();
  const { t } = useTheme();
  const [ad, setAd] = useState({ title: '', body: '', link: '' });
  const [q, setQ] = useState('');
  // company team requests (engineers who ask to post jobs for their company)
  const [members, setMembers] = useState([]);
  const loadMembers = async () => { const r = await adminMembers(); if (r.ok) setMembers(r.rows); };
  useEffect(() => { loadMembers(); }, []);
  const [fcost, setFcost] = useState(String(settings.featured_credit_cost ?? 1));
  const [seats, setSeats] = useState(String(settings.default_company_users ?? 1));
  const show = (r, okMsg) => Alert.alert(r.ok ? 'Done' : 'Failed', r.ok ? okMsg : r.msg);
  const pendingJobs = jobs.filter((j) => !j.published);
  const [stats, setStats] = useState(null);
  useEffect(() => { adminStats().then(setStats); }, []);
  const [cron, setCron] = useState(null);
  const loadCron = async () => { setCron(await adminCronStatus()); };
  useEffect(() => { loadCron(); }, []);
  const series = stats?.series || [];
  const weekUsers = series.length > 7 ? series[series.length - 1].users - series[series.length - 8].users : null;
  const weekJobs = series.length > 7 ? series[series.length - 1].jobs - series[series.length - 8].jobs : null;

  const addAd = async () => {
    if (!ad.title) return Alert.alert('Missing info', 'Ad title is required.');
    const r = await saveAd(ad);
    if (r.ok) setAd({ title: '', body: '', link: '' }); else show(r, '');
  };
  const pending = featuredRequests.filter((f) => f.status === 'pending');
  const openReports = reports.filter((r) => r.status === 'open');
  const nameOf = (id) => users.find((u) => u.id === id)?.name || '—';
  const confirmSuspend = (u) => Alert.alert(u.suspended ? 'Unsuspend account?' : 'Suspend account?',
    `${u.name} will ${u.suspended ? 'regain' : 'lose'} access to the app.`,
    [{ text: 'Cancel', style: 'cancel' }, { text: 'Confirm', style: u.suspended ? 'default' : 'destructive',
      onPress: () => setSuspended(u.id, !u.suspended) }]);

  return (
    <Screen>
      <Head>Overview</Head>
      {!stats && <Loading />}
      {stats && stats.ok === false && <Txt m>Statistics are for the owner only.</Txt>}
      {stats && stats.ok !== false && <Row style={{ flexWrap: 'wrap' }}>
        {[['Users', stats.users], ['Jobs', stats.jobs], ['Companies', stats.companies], ['Applications', stats.applications],
          ['New users (7 days)', weekUsers], ['New jobs (7 days)', weekJobs]].map(([k, v]) => (
          <Card key={k} style={{ width: '48%', margin: 4 }}><Txt m s={13}>{k}</Txt><Txt b s={22}>{v ?? 0}</Txt></Card>
        ))}
      </Row>}
      <Head>Monetization switches</Head>
      <Card>
        {[
          ['featured_enabled', 'Featured jobs enabled'],
          ['ads_enabled', 'Ads enabled'],
          ['enforce_packages', 'Enforce HR packages (limits apply)'],
        ].map(([k, label]) => (
          <Row key={k} style={{ justifyContent: 'space-between', paddingVertical: 6 }}>
            <Txt>{label}</Txt>
            <Switch value={!!settings[k]} onValueChange={(v) => updateSetting(k, v)} trackColor={{ true: t.y }} />
          </Row>
        ))}
        <Txt m s={13}>The featured price is now charged in credits (below). The old featured_price number is not used in any calculation.</Txt>
        <Field label="Credits per featured job" helper="Charged once when the featured request is approved (the 7 featured days start then), not when the job is posted. Free while the office plan still has featured jobs left this month." keyboardType="numeric" value={fcost} onChangeText={setFcost} />
        <Btn title="Save credits per featured job" outline onPress={() => updateSetting('featured_credit_cost', Math.max(0, parseInt(fcost, 10) || 0))} />
        <Field label="Seats without an office plan" helper="Team members a company without a plan may have." keyboardType="numeric" value={seats} onChangeText={setSeats} />
        <Btn title="Save seats" outline onPress={() => updateSetting('default_company_users', Math.max(1, parseInt(seats, 10) || 1))} />
      </Card>

      <Head>Scheduled jobs (cron)</Head>
      <Card>
        {!cron && <Loading />}
        {cron && cron.pg_cron === false && <Banner tone="err" icon="alert-circle-outline" title="pg_cron is not enabled"
          body="Database > Extensions > pg_cron, then tap Fix now." />}
        {cron && cron.pg_cron === true && (cron.missing || []).length === 0 &&
          <Txt m s={13}>All scheduled jobs are present ({cron.expected}).</Txt>}
        {cron && cron.pg_cron === true && (cron.missing || []).length > 0 &&
          <Banner tone="err" icon="alert-circle-outline" title={`${cron.missing.length} scheduled jobs missing`} body={cron.missing.join(', ')} />}
        {(cron?.jobs || []).map((j) => <Txt key={j.name} m s={13}>{j.name} · {j.schedule} · {j.active ? 'active' : 'paused'}</Txt>)}
        <Btn small outline title="Fix now (re-schedule all)" onPress={async () => {
          const r = await fixCron();
          if (r && r.ok === false) Alert.alert('Cron', r.msg || 'Failed');
          loadCron();
        }} />
      </Card>

      <Head>Plans & company credits</Head>
      <Card>
        <Txt m s={13}>Prices, job packs, office limits and company credits are edited on their own screen. The app reads them from the plans table.</Txt>
        <Btn title="Open plans & credits" onPress={() => navigation.navigate('AdminPlans')} />
      </Card>
      <Head>Old packages (removed)</Head>
      <Card>
        <Txt m s={13}>The old monthly packages (subscriptions) no longer affect a company. All selling and
        subscribing happens on Plans &amp; credits: job packs come from wallet_transactions and the office subscription from company_subscriptions.</Txt>
        <Btn small outline title="Open plans & credits" onPress={() => navigation.navigate('AdminPlans')} style={{ marginTop: 8, alignSelf: 'flex-start' }} />
      </Card>

      <Head>Jobs awaiting review ({pendingJobs.length})</Head>
      {pendingJobs.length === 0 && <Txt m>No jobs waiting for review.</Txt>}
      {pendingJobs.map((j) => (
        <Card key={j.id}>
          <Txt b>{j.title}</Txt>
          <Txt m s={13}>{j.company} · {j.dept} · {j.city || '—'} · skills: {(j.requiredSkills || []).join(', ') || 'none (dept match)'}</Txt>
          <Txt s={13} style={{ marginTop: 4 }}>{j.desc}</Txt>
          <Row>
            <Btn title="Approve" onPress={async () => show(await reviewJob(j.id, true), 'Job published. Matched engineers notified.')} style={{ flex: 1 }} />
            <Btn title="Reject" danger onPress={async () => show(await reviewJob(j.id, false, 'Please fix the details and resubmit.'), 'Job rejected.')} style={{ flex: 1, marginLeft: 8 }} />
          </Row>
        </Card>
      ))}
      <Head>Team requests ({members.filter((m) => !m.approved).length})</Head>
      {members.length === 0 && <Txt m>No team members yet.</Txt>}
      {members.map((m) => {
        const full = !m.approved && Number(m.used) >= Number(m.lim);
        return (
          <Card key={m.company_id + m.user_id}>
            <Txt b>{m.user_name}</Txt>
            <Txt m s={13}>{m.company_name} · {m.role} · seats {m.used} of {m.lim}</Txt>
            <Row>
              {!m.approved && <Btn title={full ? 'Seats are full' : 'Approve'} onPress={full ? undefined : async () => { show(await approveMember(m.company_id, m.user_id), 'Member approved.'); loadMembers(); }} outline={full} style={{ flex: 1 }} />}
              <Btn title={m.approved ? 'Remove from team' : 'Reject'} danger onPress={() => Alert.alert(m.approved ? 'Remove from team?' : 'Reject this request?', m.user_name,
                [{ text: 'Cancel', style: 'cancel' }, { text: m.approved ? 'Remove' : 'Reject', style: 'destructive', onPress: async () => { show(await removeMember(m.company_id, m.user_id), 'Done.'); loadMembers(); } }])}
                style={{ flex: 1, marginLeft: m.approved ? 0 : 8 }} />
            </Row>
          </Card>
        );
      })}
      <Head>Paid featured jobs ({jobs.filter((j) => j.featured).length})</Head>
      {jobs.filter((j) => j.featured).length === 0 && <Txt m>No featured jobs.</Txt>}
      {jobs.filter((j) => j.featured).map((j) => (
        <Card key={j.id}>
          <Txt b numberOfLines={2}>{j.title}</Txt>
          <Txt m s={13}>{j.company} · {j.featuredUntil ? 'until ' + j.featuredUntil : 'no end date'}</Txt>
          <Btn small outline danger title="Remove featured" style={{ marginTop: 8, alignSelf: 'flex-start' }}
            onPress={() => Alert.alert('Remove featured?', 'The unused days are refunded pro rata (fee × days left ÷ 7). Nothing is refunded if the featured job was free on their plan or no days were left.',
              [{ text: 'Cancel', style: 'cancel' }, { text: 'Remove', style: 'destructive', onPress: async () => show(await adminUnfeature(j.id), 'Featured removed.') }])} />
        </Card>
      ))}
      <Head>Featured requests ({pending.length})</Head>
      {pending.length === 0 && <Txt m>No pending requests.</Txt>}
      {pending.map((f) => (
        <Card key={f.id}>
          <Txt b>{jobOf(f.jobId)?.title || 'Job'}</Txt>
          <Txt m s={13}>{nameOf(f.hrId)} · {f.fee > 0 ? `${f.fee} credits (charged when you approve)` : 'no charge (plan allowance)'}</Txt>
          <Row>
            <Btn title="Approve" onPress={async () => show(await reviewFeatured(f.id, true), 'Job is now featured.')} style={{ flex: 1 }} />
            <Btn title="Reject" danger onPress={async () => show(await reviewFeatured(f.id, false), 'Request rejected.')} style={{ flex: 1, marginLeft: 8 }} />
          </Row>
        </Card>
      ))}

      <Head>Ads</Head>
      <Field placeholder="Ad title" value={ad.title} onChangeText={(v) => setAd({ ...ad, title: v })} />
      <Field placeholder="Ad text" multiline value={ad.body} onChangeText={(v) => setAd({ ...ad, body: v })} />
      <Field placeholder="Link (optional)" autoCapitalize="none" value={ad.link} onChangeText={(v) => setAd({ ...ad, link: v })} />
      <Btn title="Add ad" onPress={addAd} />
      {ads.map((x) => (
        <Card key={x.id}>
          <Txt b>{x.title}</Txt>
          <Txt m s={13}>{x.body}</Txt>
          <Row>
            <Btn title={x.active ? 'Hide' : 'Show'} outline onPress={() => toggleAd(x)} style={{ flex: 1 }} />
            <Btn title="Delete" danger onPress={() => Alert.alert('Delete ad?', `"${x.title}" will be removed.`, [
              { text: 'Cancel', style: 'cancel' }, { text: 'Delete', style: 'destructive', onPress: () => deleteAd(x.id) }])} style={{ flex: 1, marginLeft: 8 }} />
          </Row>
        </Card>
      ))}

      <Head>Reports ({openReports.length})</Head>
      {openReports.length === 0 && <Txt m>No open reports.</Txt>}
      {openReports.map((r) => {
        const target = users.find((u) => u.id === r.targetUserId);
        const job = jobOf(r.jobId);
        return (
          <Card key={r.id}>
            <Txt b>{r.reason}</Txt>
            <Txt m s={13}>{target ? `User: ${target.name}` : ''}{job ? `Job: ${job.title}` : ''}</Txt>
            <Row>
              {target && (
                <Btn title={target.suspended ? 'Unsuspend' : 'Suspend'} danger={!target.suspended} outline={target.suspended}
                  onPress={() => confirmSuspend({ ...target, id: target.id })} style={{ flex: 1 }} />
              )}
              <Btn title="Resolve" outline onPress={() => resolveReport(r.id)} style={{ flex: 1, marginLeft: 8 }} />
            </Row>
          </Card>
        );
      })}

      <Head>Companies</Head>
      <CompaniesAdmin />
      <Head>Admin activity log</Head>
      {audit.length === 0 && <Txt m>No recorded actions yet.</Txt>}
      {audit.slice(0, 20).map((x) => (
        <Card key={x.id}><Txt b s={13}>{x.action.replace('_', ' ')}</Txt>
          <Txt m s={13}>{x.detail} · {String(x.created_at).slice(0, 16).replace('T', ' ')}</Txt></Card>
      ))}
      <Head>Users</Head>
      <Field placeholder="Search name, company, title" value={q} onChangeText={setQ} />
      {users.filter((u) => u.role !== 'admin' && `${u.name} ${u.company || ''} ${u.title || ''}`.toLowerCase().includes(q.toLowerCase()))
        .slice(0, 50).map((u) => (
          <Card key={u.id}>
            <Row style={{ justifyContent: 'space-between' }}>
              <View style={{ flex: 1 }}>
                <Txt b>{u.name}</Txt>
                <Txt m s={13}>{u.role} · {u.verified}{u.suspended ? ' · SUSPENDED' : ''}</Txt>
              </View>
              <Chip label={u.suspended ? 'Unsuspend' : 'Suspend'} onPress={() => confirmSuspend(u)} />
            </Row>
          </Card>
        ))}
    </Screen>
  );
}

// ---------------------------------------------------------------------
// Plans screen (owner): price, number of jobs, validity and limits of every plan.
// The app and the database read these rows: nothing is typed into the code.
// ---------------------------------------------------------------------
const toIntOrNull = (v) => {
  const x = String(v ?? '').trim();
  if (x === '') return { ok: true, v: null };
  return /^\d+$/.test(x) ? { ok: true, v: Number(x) } : { ok: false };
};

function PlanEditor({ p, onSaved }) {
  const { adminSavePlan } = useApp();
  const { t } = useTheme();
  const [name, setName] = useState(p.name_ar);
  const [price, setPrice] = useState(String(p.price));
  const [jobs, setJobs] = useState(p.jobs == null ? '' : String(p.jobs));
  const [days, setDays] = useState(p.validity_days == null ? '' : String(p.validity_days));
  const [limits, setLimits] = useState(JSON.stringify(p.limits || {}, null, 1));
  const [active, setActive] = useState(!!p.active);
  const isPack = p.kind === 'job_pack';
  const save = async () => {
    const pr = Number(price);
    if (!name.trim()) return Alert.alert('Missing', 'The plan needs a name.');
    if (!(pr >= 0) || price.trim() === '') return Alert.alert('Check the price', 'The price must be a number, 0 or more.');
    const j = toIntOrNull(jobs); const d = toIntOrNull(days);
    if (!j.ok || !d.ok) return Alert.alert('Check the numbers', 'Jobs and validity days are whole numbers, or empty.');
    if (isPack && j.v == null) return Alert.alert('Check the jobs', 'A job pack needs a number of jobs.');
    let lim;
    try { lim = JSON.parse(limits || '{}'); } catch (e) { return Alert.alert('Check the limits', 'The limits are not valid JSON. Example: {"contacts": 50, "stats": true}'); }
    if (!lim || typeof lim !== 'object' || Array.isArray(lim) || Object.values(lim).some((x) => typeof x !== 'number' && typeof x !== 'boolean')) {
      return Alert.alert('Check the limits', 'The limits must be an object whose values are numbers or true/false.');
    }
    const r = await adminSavePlan(p.code, { name_ar: name.trim(), price: pr, jobs: j.v, validity_days: d.v, limits: lim, active });
    Alert.alert(r.ok ? 'Saved' : 'Failed', r.ok ? `${name.trim()}: ${pr} ${p.currency}. The app shows it now.` : r.msg);
    if (r.ok) onSaved();
  };
  return (
    <Card>
      <Row style={{ justifyContent: 'space-between' }}><Txt b>{p.code}</Txt><Chip label={p.kind} /></Row>
      <Field label="Name" helper="Shown to companies." value={name} onChangeText={setName} />
      <Field label={`Price (${p.currency})`} helper="Numbers only." keyboardType="numeric" value={price} onChangeText={setPrice} />
      {isPack && <Field label="Number of jobs" helper="How many job posts the pack gives." keyboardType="numeric" value={jobs} onChangeText={setJobs} />}
      {isPack && <Field label="Validity (days)" helper="Empty = no expiry. Recorded only: it does not end the credits by itself yet." keyboardType="numeric" value={days} onChangeText={setDays} />}
      {!isPack && <Field label="Limits" helper={'JSON: contacts, featured, users, daily_requests (numbers), stats, export (true/false).'} multiline autoCapitalize="none" value={limits} onChangeText={setLimits} style={{ minHeight: 120 }} />}
      <Row style={{ justifyContent: 'space-between', paddingVertical: 6 }}>
        <Txt>Offered to companies</Txt>
        <Switch value={active} onValueChange={setActive} trackColor={{ true: t.y }} />
      </Row>
      <Btn title="Save plan" onPress={save} />
    </Card>
  );
}

export function AdminPlans() {
  const { adminPlans, adminCompanies, adminGrantPack, adminAssignOffice } = useApp();
  const [plans, setPlans] = useState(null);
  const [cos, setCos] = useState([]);
  const [co, setCo] = useState(null);
  const [pl, setPl] = useState(null);
  const [months, setMonths] = useState(1);
  const [err, setErr] = useState(null);
  const load = async () => {
    const [a, b] = await Promise.all([adminPlans(), adminCompanies()]);
    if (a.ok) setPlans(a.rows); else setErr(a.msg);
    if (b.ok) setCos(b.rows);
  };
  useEffect(() => { load(); }, []);
  const chosen = (plans || []).find((p) => p.code === pl);
  const doSell = async () => {
    const r = chosen.kind === 'job_pack' ? await adminGrantPack(co, chosen.code) : await adminAssignOffice(co, chosen.code, months);
    Alert.alert(r.ok ? 'Done' : 'Failed', r.msg);
  };
  const sell = () => {
    if (!co || !chosen) return Alert.alert('Missing', 'Choose a company and a plan.');
    const cname = cos.find((c) => c.id === co)?.name;
    Alert.alert('Confirm payment received?', `${chosen.name_ar} for ${cname}. Credits are added right away.`,
      [{ text: 'Cancel', style: 'cancel' }, { text: 'Confirm', onPress: doSell }]);
  };
  if (err) return <Screen><Txt m>{err}</Txt></Screen>;
  if (!plans) return <Screen><Loading /></Screen>;
  return (
    <Screen>
      <Head>Plans</Head>
      {plans.map((p) => <PlanEditor key={p.code + '|' + p.price + '|' + p.jobs + '|' + p.validity_days + '|' + p.active + '|' + JSON.stringify(p.limits)} p={p} onSaved={load} />)}
      <Head>Sell or start (after the payment is confirmed)</Head>
      <Txt m s={13} style={{ marginBottom: 6 }}>Company</Txt>
      <Chips>{cos.map((c) => <Chip key={c.id} label={c.name + (c.verified ? ' ✓' : '')} on={co === c.id} onPress={() => setCo(c.id)} />)}</Chips>
      <Txt m s={13} style={{ marginBottom: 6 }}>Plan</Txt>
      <Chips>{plans.filter((p) => p.active).map((p) => <Chip key={p.code} label={p.name_ar} on={pl === p.code} onPress={() => setPl(p.code)} />)}</Chips>
      {!!chosen && chosen.kind !== 'job_pack' && <Chips>{[1, 3, 6, 12].map((m) => <Chip key={m} label={`${m} mo`} on={months === m} onPress={() => setMonths(m)} />)}</Chips>}
      <Btn title="Confirm" onPress={sell} />
    </Screen>
  );
}

// Companies: the owner verifies a company (separate from verifying the HR account)
function CompaniesAdmin() {
  const { adminCompanies, adminSetCompanyVerified } = useApp();
  const [rows, setRows] = useState(null);
  const [q, setQ] = useState('');
  const load = () => adminCompanies().then((r) => setRows(r.ok ? r.rows : []));
  useEffect(() => { load(); }, []);
  const toggle = (c) => Alert.alert(c.verified ? 'Remove verification?' : 'Verify this company?',
    `${c.name} will ${c.verified ? 'lose' : 'get'} the verified badge.`,
    [{ text: 'Cancel', style: 'cancel' }, { text: 'Confirm', onPress: async () => {
      const r = await adminSetCompanyVerified(c.id, !c.verified);
      if (!r.ok) Alert.alert('Failed', r.msg); else load();
    } }]);
  if (!rows) return <Loading />;
  const list = rows.filter((c) => c.name.toLowerCase().includes(q.toLowerCase())).slice(0, 50);
  return (<>
    <Field placeholder="Search company" value={q} onChangeText={setQ} />
    {list.length === 0 && <Txt m>No companies.</Txt>}
    {list.map((c) => (
      <Card key={c.id}>
        <Row style={{ justifyContent: 'space-between' }}>
          <View style={{ flex: 1 }}>
            <Txt b numberOfLines={1}>{c.name}</Txt>
            {!!c.linkedin && <Txt m s={13} numberOfLines={1} onPress={() => Linking.openURL(/^https?:/i.test(c.linkedin) ? c.linkedin : 'https://' + c.linkedin)}>{c.linkedin}</Txt>}
          </View>
          <Chip label={c.verified ? 'Verified ✓' : 'Verify'} on={!!c.verified} onPress={() => toggle(c)} />
        </Row>
      </Card>
    ))}
  </>);
}
