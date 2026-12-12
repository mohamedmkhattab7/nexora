import React, { useState, useEffect } from 'react';
import { View, Alert, Linking } from 'react-native';
import { Screen, Txt, Btn, Card, Field, Row, Avatar, Verified } from '../ui';
import { useApp } from '../store';
import { JobCard } from './Main';

// Saved searches: list and delete
export function SavedSearches() {
  const { searches, deleteSearch } = useApp();
  return (
    <Screen>
      {searches.length === 0 && <Txt m>No saved searches yet. Use "Save this search" on the Jobs screen.</Txt>}
      {searches.map((s) => (
        <Card key={s.id}>
          <Txt b>{[s.keyword, s.dept, s.city].filter(Boolean).join(' · ') || 'All jobs'}</Txt>
          <Txt m s={13}>You will be notified when a matching job is approved.</Txt>
          <Btn title="Delete" danger small onPress={() => Alert.alert('Delete', 'Remove this saved search?', [
            { text: 'Cancel', style: 'cancel' },
            { text: 'Delete', style: 'destructive', onPress: () => deleteSearch(s.id) },
          ])} />
        </Card>
      ))}
    </Screen>
  );
}

// Company public page: name, verified badge, open jobs
export function CompanyPage({ route, navigation }) {
  const { userOf, jobs, ensureUser } = useApp();
  useEffect(() => { ensureUser(route.params.id); }, [route.params.id]);
  const hr = userOf(route.params.id);
  if (!hr) return <Screen><Txt m>Company not found.</Txt></Screen>;
  const list = jobs.filter((j) => j.hrId === hr.id && j.published && j.open);
  const site = hr.linkedin ? (hr.linkedin.startsWith('http') ? hr.linkedin : 'https://' + hr.linkedin) : null;
  return (
    <Screen>
      <Row>
        <Avatar name={hr.company || hr.name} size={56} />
        <View style={{ flex: 1, marginLeft: 10 }}>
          <Row><Txt b s={18}>{hr.company || hr.name} </Txt><Verified on={hr.verified === 'Verified'} size={17} /></Row>
          <Txt m s={13}>Contact: {hr.name}{hr.title ? ' · ' + hr.title : ''}</Txt>
        </View>
      </Row>
      {site && <Btn title="LinkedIn" outline onPress={() => Linking.openURL(site)} />}
      <Txt b s={16} style={{ marginTop: 16, marginBottom: 8 }}>Open jobs ({list.length})</Txt>
      {list.length === 0 && <Txt m>No open jobs right now.</Txt>}
      {list.map((j) => <JobCard key={j.id} job={j} nav={navigation} />)}
    </Screen>
  );
}

// Password recovery: email code + new password
export function ResetPassword({ route }) {
  const { resetPassword } = useApp();
  const [email, setEmail] = useState(route?.params?.email || '');
  const [code, setCode] = useState(''); const [pw, setPw] = useState(''); const [busy, setBusy] = useState(false);
  const go = async () => {
    if (!email || code.trim().length < 6 || pw.length < 6) {
      return Alert.alert('Check the fields', 'Enter your email, the 6-digit code from the email, and a new password (6+ characters).');
    }
    setBusy(true);
    const r = await resetPassword(email, code, pw);
    setBusy(false);
    if (!r.ok) Alert.alert('Failed', r.msg);
    else Alert.alert('Done', 'Your password was changed. You are now logged in.');
  };
  return (
    <Screen>
      <Txt m s={13} style={{ marginBottom: 8 }}>We emailed you a 6-digit code. Enter it below with a new password.</Txt>
      <Field placeholder="Email" autoCapitalize="none" keyboardType="email-address" value={email} onChangeText={setEmail} />
      <Field placeholder="6-digit code" keyboardType="number-pad" value={code} onChangeText={setCode} />
      <Field placeholder="New password (6+ characters)" secureTextEntry value={pw} onChangeText={setPw} />
      <Btn title={busy ? 'Please wait...' : 'Reset password'} onPress={busy ? undefined : go} />
    </Screen>
  );
}
