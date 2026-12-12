import React, { useEffect, useState } from 'react';
import { Alert, View } from 'react-native';
import * as ImagePicker from 'expo-image-picker';
import { useNavigation } from '@react-navigation/native';
import { Screen, Txt, Btn, Card, Chip, Field, Row, Avatar, EmptyState, Banner, fmtDate } from '../ui';
import { useApp } from '../store';

// what each key of plans.limits means (the numbers come from the database, only the wording is here)
const LIMIT_LABEL = {
  contacts: 'Contact credits per month', featured: 'Featured jobs', users: 'Team members', daily_requests: 'Contact requests per day',
  stats: 'Job statistics', export: 'Export applicants',
};
const limitText = (k, v) => `${LIMIT_LABEL[k] || k}: ${v === true ? 'included' : v === false ? 'not included' : v}`;

// a progress bar: used of limit (limit comes from the plan, nothing is typed here)
const Bar = ({ used, limit }) => {
  const pct = limit > 0 ? Math.min(100, Math.round((used / limit) * 100)) : 0;
  return (
    <View style={{ height: 8, borderRadius: 4, backgroundColor: 'rgba(128,128,128,0.25)', marginTop: 6, overflow: 'hidden' }}>
      <View style={{ height: 8, width: `${pct}%`, backgroundColor: pct >= 100 ? '#ef4444' : '#FFC21A' }} />
    </View>
  );
};
const Meter = ({ label, used, limit }) => {
  const left = Math.max(0, limit - used);
  return (
    <View style={{ marginTop: 10 }}>
      <Txt m s={13}>{label}: {used} of {limit} · {left} left</Txt>
      <Bar used={used} limit={limit} />
    </View>
  );
};

// COMPANY: name, LinkedIn, logo, verification, plan and credits
export function MyCompany({ navigation }) {
  const { myCompany, companyDetails, updateCompany, uploadCompanyLogo, me } = useApp();
  const [co, setCo] = useState(null);
  const [lk, setLk] = useState('');
  const [busy, setBusy] = useState(false);
  const refresh = async () => { const d = await companyDetails(); setCo(d); setLk(d?.linkedin || ''); };
  useEffect(() => { refresh(); }, [myCompany?.id]);
  if (!myCompany) return <Screen><EmptyState icon="business-outline" title="Company not set up" body="Your company is created when the NEXORA team verifies your account." /></Screen>;
  const saveLinkedin = async () => {
    setBusy(true); const r = await updateCompany({ linkedin: lk }); setBusy(false);
    Alert.alert(r.ok ? 'Saved' : 'Failed', r.ok ? 'Company LinkedIn updated.' : r.msg);
    if (r.ok) refresh();
  };
  const pickLogo = async () => {
    const r = await ImagePicker.launchImageLibraryAsync({ mediaTypes: ImagePicker.MediaTypeOptions.Images, allowsEditing: true, aspect: [1, 1], quality: 0.6 });
    if (r.canceled) return;
    setBusy(true); const x = await uploadCompanyLogo(r.assets[0].uri); setBusy(false);
    if (!x.ok) Alert.alert('Upload failed', x.msg); else refresh();
  };
  return (
    <Screen>
      <Card>
        <Row>
          <Avatar name={myCompany.name} uri={co?.logoUrl} size={64} />
          <View style={{ flex: 1 }}>
            <Txt b s={18} numberOfLines={2}>{myCompany.name}</Txt>
            <Chip label={myCompany.verified ? 'Verified company' : 'Not verified yet'} on={!!myCompany.verified} />
          </View>
        </Row>
        <Btn small outline title="Change logo" onPress={busy ? undefined : pickLogo} style={{ marginTop: 10, alignSelf: 'flex-start' }} />
        <Txt m s={12} style={{ marginTop: 6 }}>The company name is fixed. To change it, contact the NEXORA team.</Txt>
      </Card>
      {!myCompany.verified && <Banner icon="shield-checkmark-outline" title="Waiting for verification" body="Verified companies can post jobs and ask engineers for contact details." />}
      <Field label="Company LinkedIn" helper="Your company page, for example linkedin.com/company/your-company." placeholder="linkedin.com/company/..." autoCapitalize="none" value={lk} onChangeText={setLk} />
      <Btn title={busy ? 'Please wait...' : 'Save LinkedIn'} outline onPress={busy ? undefined : saveLinkedin} />

      <Card style={{ marginTop: 14 }}>
        <Txt b>Plan and credits</Txt>
        <Txt s={22} b style={{ marginTop: 4 }}>{myCompany.credits}</Txt>
        <Txt m s={13}>credits (job posts and contact requests)</Txt>
        <Txt m s={13} style={{ marginTop: 8 }}>Office plan: {myCompany.plan ? `${myCompany.plan.name} · until ${fmtDate(myCompany.plan.ends_on)}` : 'none'}</Txt>
        <Txt m s={13}>Free job this month: {myCompany.free_job_used_this_month ? 'used' : 'available'}</Txt>
        {myCompany.contacts_limit != null && <Meter label="Contact requests this month" used={myCompany.contacts_used} limit={myCompany.contacts_limit} />}
        {myCompany.featured_limit != null && <Meter label="Featured jobs this month" used={myCompany.featured_used} limit={myCompany.featured_limit} />}
        {!!myCompany.plan && <Txt m s={13}>Contact requests today: {myCompany.requests_today}{myCompany.plan.limits?.daily_requests != null ? ' / ' + myCompany.plan.limits.daily_requests : ''} · waiting: {myCompany.requests_pending}</Txt>}
        <Row>
          <Btn small title="Plans" onPress={() => navigation.navigate('Plans')} style={{ marginRight: 8, marginTop: 10 }} />
          <Btn small outline title="Contact requests" onPress={() => navigation.navigate('CompanyRequests')} style={{ marginTop: 10 }} />
        </Row>
      </Card>
      <Card>
        <Txt b>Team</Txt>
        <Txt m s={13} style={{ marginTop: 2 }}>Seats used: {myCompany.members_used} of {myCompany.members_limit}</Txt>
        <Bar used={myCompany.members_used} limit={myCompany.members_limit} />
        {(myCompany.members || []).map((m) => (
          <Row key={m.user_id} style={{ justifyContent: 'space-between', marginTop: 8 }}>
            <Txt numberOfLines={1} style={{ flex: 1 }}>{m.name}</Txt>
            <Chip label={m.approved ? m.role : 'Waiting for approval'} on={!!m.approved} />
          </Row>
        ))}
        {myCompany.members_used >= myCompany.members_limit && <Txt m s={12} style={{ marginTop: 8 }}>All seats are taken. A bigger plan adds seats.</Txt>}
      </Card>
      {me.role === 'hr' && <Btn title="Archive" outline onPress={() => navigation.navigate('Archive')} />}
    </Screen>
  );
}

// Prices, pack sizes and limits come from the plans table. Nothing is typed into the app.
export function Plans() {
  const { fetchPlans, myCompany } = useApp();
  const [rows, setRows] = useState(null);
  const [err, setErr] = useState(null);
  useEffect(() => { fetchPlans().then((r) => (r.ok ? setRows(r.rows) : setErr(r.msg))); }, []);
  const packs = (rows || []).filter((p) => p.kind === 'job_pack');
  const offices = (rows || []).filter((p) => p.kind !== 'job_pack');
  const Plan = ({ p }) => {
    const mine = myCompany?.plan?.code === p.code;
    return (
      <Card>
        <Row style={{ justifyContent: 'space-between' }}>
          <Txt b s={16} style={{ flex: 1 }}>{p.name_ar}</Txt>
          {mine && <Chip label="Your plan" on />}
        </Row>
        <Txt b s={20} style={{ marginTop: 2 }}>{Number(p.price).toLocaleString('en-US')} {p.currency}{p.kind === 'office_monthly' ? ' / month' : p.kind === 'office_annual' ? ' / year' : ''}</Txt>
        {p.jobs != null && <Txt m s={13}>{p.jobs} job post{p.jobs === 1 ? '' : 's'}{p.validity_days ? ` · valid ${p.validity_days} days` : ''}</Txt>}
        {Object.entries(p.limits || {}).map(([k, v]) => <Txt key={k} m s={13}>{limitText(k, v)}</Txt>)}
      </Card>
    );
  };
  if (err) return <Screen><Banner tone="err" icon="alert-circle-outline" title="Could not load the plans" body={err} /></Screen>;
  if (!rows) return <Screen><Txt m>Loading...</Txt></Screen>;
  return (
    <Screen>
      {myCompany && <Card><Txt m s={13}>Your balance</Txt><Txt b s={22}>{myCompany.credits} credits</Txt></Card>}
      <Txt b s={16} style={{ marginTop: 8, marginBottom: 8 }}>Job packs</Txt>
      {packs.length === 0 && <Txt m>No packs right now.</Txt>}
      {packs.map((p) => <Plan key={p.code} p={p} />)}
      <Txt b s={16} style={{ marginTop: 12, marginBottom: 8 }}>Office subscription</Txt>
      {offices.length === 0 && <Txt m>No office plans right now.</Txt>}
      {offices.map((p) => <Plan key={p.code} p={p} />)}
      <Banner icon="information-circle" title="How to subscribe" body="Payment is confirmed by the NEXORA team, then the credits or the subscription are added to your company. The first job each month is free." />
    </Screen>
  );
}

// Jobs older than their 30 days: the company keeps them, with the applicants and their CVs.
export function ArchiveList() {
  const { companyArchive } = useApp();
  const navigation = useNavigation();
  const [rows, setRows] = useState(null);
  useEffect(() => { companyArchive().then((r) => (r.ok ? setRows(r.rows) : Alert.alert('Archive', r.msg))); }, []);
  if (!rows) return <Txt m>Loading...</Txt>;
  if (rows.length === 0) return <EmptyState icon="archive-outline" title="No archived jobs" body="A job moves here 30 days after it was posted." />;
  return (<>
    {rows.map((j) => (
      <Card key={j.id}>
        <Txt b numberOfLines={2}>{j.title}</Txt>
        <Txt m s={13}>{j.dept || '—'} · posted {fmtDate(j.created_on)} · ended {fmtDate(j.expires_on)}</Txt>
        <Txt m s={13}>{j.applicants} applicant{Number(j.applicants) === 1 ? '' : 's'}</Txt>
        <Btn small outline title="Applicants and CVs" onPress={() => navigation.navigate('Applicants', { id: j.id })} style={{ marginTop: 8, alignSelf: 'flex-start' }} />
      </Card>
    ))}
  </>);
}
export const Archive = () => <Screen><ArchiveList /></Screen>;
