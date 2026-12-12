import React, { useState } from 'react';
import { Alert, View } from 'react-native';
import { Screen, Txt, Btn, Card, Chip, Chips, Field, Row, Avatar, Banner, EmptyState } from '../ui';
import { useApp } from '../store';

const AVAIL = { now: 'Available now', '1_month': 'Within a month', '2_months_plus': 'In 2+ months' };

// After a job is posted: verified engineers whose skills fit it, with one tap to ask them for contact.
// Nothing is sent without a tap, and every limit (credits, daily cap, 3 pending per engineer) is checked by the server.
export function JobMatches({ route, navigation }) {
  const { requestContact } = useApp();
  const { jobId, rows = [], skills = [] } = route.params || {};
  const [sent, setSent] = useState({});
  const [busy, setBusy] = useState(null);
  const want = skills.map((s) => s.toLowerCase());
  const ask = async (u) => {
    setBusy(u.id);
    const r = await requestContact(u.id, jobId, null);
    setBusy(null);
    if (r.ok) setSent((p) => ({ ...p, [u.id]: true }));
    else Alert.alert('Cannot send', r.msg);
  };
  return (
    <Screen>
      <Banner icon="people-outline" title="Engineers who fit this job"
        body="They only see your request. Their phone, email and CV open after they accept." />
      {rows.length === 0 && <EmptyState icon="search-outline" title="No matches yet" body="We will keep matching as engineers join." />}
      {rows.map((u) => {
        const common = (u.skills || []).filter((s) => want.includes(String(s).toLowerCase()));
        return (
          <Card key={u.id}>
            <Row>
              <Avatar name={u.name} uri={u.avatarUrl} size={46} />
              <View style={{ flex: 1 }}>
                <Txt b numberOfLines={1}>{u.name}</Txt>
                <Txt m s={13} numberOfLines={1}>{u.title || u.dept} · {u.exp} yrs experience</Txt>
                <Txt m s={13}>{u.availableIn ? AVAIL[u.availableIn] : u.looking ? 'Open to work' : 'Availability not shared'}</Txt>
              </View>
            </Row>
            {common.length > 0 && <><Txt m s={12} style={{ marginTop: 8, marginBottom: 4 }}>Matching skills</Txt>
              <Chips>{common.map((s) => <Chip key={s} label={s} on />)}</Chips></>}
            <Btn small title={sent[u.id] ? 'Request sent' : busy === u.id ? 'Sending...' : 'Request contact'}
              outline={!!sent[u.id]} onPress={sent[u.id] || busy ? undefined : () => ask(u)} style={{ marginTop: 8, alignSelf: 'flex-start' }} />
          </Card>
        );
      })}
      <Btn title="Skip" outline onPress={() => navigation.replace('MyJobs')} />
    </Screen>
  );
}

// ENGINEER: "Post a job for my team". Shows the conditions first, then the request, then (once approved) the post button.
export function TeamPost({ navigation }) {
  const { me, membership, myCompany, requestMembership, settings } = useApp();
  const [name, setName] = useState(me.currentCompany || '');
  const [busy, setBusy] = useState(false);
  const send = async () => {
    setBusy(true); const r = await requestMembership(name); setBusy(false);
    Alert.alert(r.ok ? 'Request sent' : 'Cannot send', r.msg);
  };
  const approved = membership?.status === 'approved';
  const cost = settings.featured_credit_cost ?? 1;
  return (
    <Screen>
      <Card>
        <Txt b s={16}>Post a job for your team</Txt>
        <Txt m s={13} style={{ marginTop: 6 }}>Requirements</Txt>
        <Txt s={13}>• A verified NEXORA account.</Txt>
        <Txt s={13}>• The NEXORA team approves you as a member of your company.</Txt>
        <Txt s={13}>• Seats depend on the company plan.</Txt>
        <Txt m s={13} style={{ marginTop: 8 }}>Price</Txt>
        <Txt s={13}>• The first job of each month for the company is free.</Txt>
        <Txt s={13}>• After that each job uses one credit from the company balance.</Txt>
        <Txt s={13}>• A featured listing lasts 7 days and costs {cost} credit{Number(cost) === 1 ? '' : 's'}, unless the office plan still has featured jobs left this month.</Txt>
        <Txt m s={13} style={{ marginTop: 8 }}>What you get</Txt>
        <Txt s={13}>• Matching engineers are notified when the job is published.</Txt>
        <Txt s={13}>• Applicants and their CVs, and the job under My Jobs.</Txt>
      </Card>
      {!membership && <>
        <Field label="Company name" helper="Write it exactly as your colleagues do." placeholder="Company name" value={name} onChangeText={setName} />
        <Btn title={busy ? 'Please wait...' : 'Ask to join my company'} onPress={busy ? undefined : send} />
      </>}
      {membership?.status === 'pending' && <Banner icon="time-outline" title="Waiting for approval"
        body={`Your request to join ${membership.company_name} is with the NEXORA team. You will get a notification.`} />}
      {approved && <>
        <Banner icon="checkmark-circle-outline" title={`You are on the team of ${membership.company_name}`}
          body={myCompany ? `${myCompany.credits} credits · free job this month: ${myCompany.free_job_used_this_month ? 'used' : 'available'}` : undefined} />
        <Btn title="Post a job" onPress={() => navigation.navigate('PostJob')} />
        <Btn title="My jobs" outline onPress={() => navigation.navigate('MyJobs')} />
        <Btn title="Company and team" outline onPress={() => navigation.navigate('MyCompany')} />
      </>}
    </Screen>
  );
}
