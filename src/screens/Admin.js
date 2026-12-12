import React, { useEffect, useState } from 'react';
import { View, Linking, Alert } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { Screen, Txt, Btn, Card, Row, Chip, Avatar, Verified, Header } from '../ui';
import { useTheme } from '../theme';
import { useApp, DEPTS, verifyKindLabel } from '../store';

// one waiting account: the document type the engineer chose, and the file from the private verification bucket
function PendingCard({ u }) {
  const { setVerification, verifyDocUrl, verifyInfo } = useApp();
  const [info, setInfo] = useState(null);
  useEffect(() => { if (u.role === 'engineer') verifyInfo(u.id).then(setInfo); }, [u.id]);
  const open = async () => { const url = await verifyDocUrl(u.id); if (url) Linking.openURL(url); else Alert.alert('Document', 'No document found.'); };
  const decide = (status, label) => Alert.alert(`${label} ${u.name}?`, status === 'Verified' ? 'The document is deleted after approval.' : 'The person is notified.',
    [{ text: 'Cancel', style: 'cancel' }, { text: label, style: status === 'Rejected' ? 'destructive' : 'default', onPress: async () => { const r = await setVerification(u.id, status); if (!r.ok) Alert.alert('Failed', r.msg); } }]);
  return (
    <Card>
      <Row><Avatar name={u.name} uri={u.avatarUrl} /><View style={{ flex: 1 }}><Txt b numberOfLines={1}>{u.name}</Txt><Txt m s={13} numberOfLines={1}>{u.role.toUpperCase()} · {u.company || u.title}</Txt></View></Row>
      {u.role === 'engineer' && <Txt m s={13} style={{ marginTop: 6 }}>Document: {info ? (info.hasFile ? verifyKindLabel(info.kind) : 'none uploaded') : '...'}</Txt>}
      {u.role === 'engineer' && <Btn title="View document" outline onPress={open} />}
      {u.role === 'hr' && u.linkedin ? <Btn title="Open LinkedIn" outline onPress={() => Linking.openURL(/^https?:/i.test(u.linkedin) ? u.linkedin : 'https://' + u.linkedin)} /> : null}
      <Row><Btn title="Approve" onPress={() => decide('Verified', 'Approve')} style={{ flex: 1 }} />
        <Btn title="Resubmit" outline onPress={() => decide('Resubmission Required', 'Resubmit')} style={{ flex: 1, marginLeft: 6 }} />
        <Btn title="Reject" danger onPress={() => decide('Rejected', 'Reject')} style={{ flex: 1, marginLeft: 6 }} /></Row>
    </Card>
  );
}

export function AdminDashboard({ navigation }) {
  const { users, jobs, apps, deleteJob } = useApp();
  const { t } = useTheme();
  const people = users.filter((u) => u.role !== 'admin');
  const stats = [['Total Users', people.length, 'people', t.blue], ['Total Jobs', jobs.length, 'briefcase', t.y], ['Companies', users.filter((u) => u.role === 'hr').length, 'business', t.ok], ['Applications', apps.length, 'paper-plane', '#a855f7']];
  const pending = people.filter((u) => u.verified === 'Pending Review');
  const eng = people.filter((u) => u.role === 'engineer');
  return (
    <Screen>
      <Header title="Dashboard Overview" />
      <Txt m style={{ marginTop: -8, marginBottom: 12 }}>Platform insights and statistics</Txt>
      <View style={{ flexDirection: 'row', flexWrap: 'wrap', justifyContent: 'space-between' }}>
        {stats.map(([k, v, ic, c]) => <Card key={k} style={{ width: '48%' }}><Ionicons name={ic} size={24} color={c} /><Txt b s={26}>{v}</Txt><Txt m>{k}</Txt></Card>)}
      </View>
      <Btn title="Business, reports & users" onPress={() => navigation.navigate('AdminTools')} />
      <Btn title="Plans & company credits" outline onPress={() => navigation.navigate('AdminPlans')} />
      <Txt b s={16} style={{ marginTop: 16, marginBottom: 8 }}>Top engineering departments</Txt>
      <Card>
        {DEPTS.map((d) => {
          const n = eng.filter((u) => u.dept === d).length; const pct = eng.length ? Math.round((n / eng.length) * 100) : 0;
          return <View key={d} style={{ marginBottom: 8 }}><Row style={{ justifyContent: 'space-between' }}><Txt s={13}>{d}</Txt><Txt m s={13}>{pct}% · {n}</Txt></Row>
            <View style={{ height: 6, borderRadius: 3, backgroundColor: t.chip }}><View style={{ height: 6, borderRadius: 3, width: `${pct}%`, backgroundColor: t.y }} /></View></View>;
        })}
      </Card>
      <Txt b s={16} style={{ marginVertical: 8 }}>Verification requests</Txt>
      {pending.length === 0 && <Txt m>No pending requests.</Txt>}
      {pending.map((u) => <PendingCard key={u.id} u={u} />)}
      <Txt b s={16} style={{ marginVertical: 8 }}>Jobs management</Txt>
      {jobs.map((j) => <Card key={j.id}><Row style={{ justifyContent: 'space-between' }}><View style={{ flex: 1 }}><Txt b>{j.title}</Txt><Txt m s={13}>{j.company}</Txt></View><Chip label="Delete" onPress={() => Alert.alert('Delete job?', `"${j.title}" and all its applications will be removed.`, [
  { text: 'Cancel', style: 'cancel' }, { text: 'Delete', style: 'destructive', onPress: () => deleteJob(j.id) }])} /></Row></Card>)}
      <Txt b s={16} style={{ marginVertical: 8 }}>Users</Txt>
      {people.map((u) => <Card key={u.id}><Row style={{ justifyContent: 'space-between' }}><Row><Txt b>{u.name} </Txt><Verified on={u.verified === 'Verified'} /></Row><Chip label={u.verified || 'n/a'} /></Row><Txt m s={13}>{u.role}</Txt></Card>)}
    </Screen>
  );
}
