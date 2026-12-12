import React from 'react';
import { Alert, Linking, View } from 'react-native';
import { Screen, Txt, Btn, Card, Row, Chip, EmptyState, Banner, fmtDate } from '../ui';
import { useApp } from '../store';

const LABEL = { pending: 'Waiting for answer', accepted: 'Accepted', declined: 'Declined', expired: 'Expired', withdrawn: 'Withdrawn' };
const waNumber = (p) => { const d = (p || '').replace(/\D/g, ''); return d.startsWith('0') ? '20' + d.slice(1) : d; };

// ENGINEER: incoming contact requests (accept / decline) and the history of who asked to contact you.
// All rules (7-day expiry, refund of the company's credit, who sees your phone) live in the database functions.
export function ContactRequests() {
  const { contactReqs, respondContact } = useApp();
  const pending = contactReqs.filter((r) => r.status === 'pending');
  const past = contactReqs.filter((r) => r.status !== 'pending');
  const answer = async (r, accept) => {
    const res = await respondContact(r.id, accept);
    Alert.alert(res.ok ? 'Done' : 'Cannot update', res.msg);
  };
  const confirm = (r, accept) => Alert.alert(
    accept ? 'Share your details?' : 'Decline this request?',
    accept ? `${r.company_name} will see your phone, email and CV.` : `${r.company_name} will not see your details.`,
    [{ text: 'Cancel', style: 'cancel' }, { text: accept ? 'Accept' : 'Decline', style: accept ? 'default' : 'destructive', onPress: () => answer(r, accept) }]);
  return (
    <Screen>
      <Txt b s={16} style={{ marginBottom: 8 }}>Waiting for your answer ({pending.length})</Txt>
      {pending.length === 0 && <EmptyState icon="mail-open-outline" title="No pending requests" body="Companies that want to contact you will appear here. Your details stay hidden until you accept." />}
      {pending.map((r) => (
        <Card key={r.id}>
          <Txt b>{r.company_name}{r.job_title ? ' · ' + r.job_title : ''}</Txt>
          {!!r.message && <Txt m s={13} style={{ marginTop: 4 }}>"{r.message}"</Txt>}
          <Txt m s={13} style={{ marginTop: 4 }}>Sent {fmtDate(r.created_at)} · expires {fmtDate(r.expires_at)}</Txt>
          <Row>
            <Btn title="Accept" onPress={() => confirm(r, true)} style={{ flex: 1 }} />
            <Btn title="Decline" outline onPress={() => confirm(r, false)} style={{ flex: 1, marginLeft: 8 }} />
          </Row>
        </Card>
      ))}
      <Txt b s={16} style={{ marginTop: 18, marginBottom: 8 }}>History</Txt>
      {past.length === 0 && <Txt m>Nothing yet.</Txt>}
      {past.map((r) => (
        <Card key={r.id}>
          <Row style={{ justifyContent: 'space-between' }}>
            <Txt b numberOfLines={1} style={{ flex: 1 }}>{r.company_name}</Txt>
            <Chip label={LABEL[r.status] || r.status} on={r.status === 'accepted'} />
          </Row>
          {!!r.job_title && <Txt m s={13} numberOfLines={1}>{r.job_title}</Txt>}
          <Txt m s={13}>Asked {fmtDate(r.created_at)}{r.decided_at ? ' · answered ' + fmtDate(r.decided_at) : ''}</Txt>
        </Card>
      ))}
    </Screen>
  );
}

// COMPANY: requests sent, accepted (with contact details) and declined, plus the credit balance.
export function CompanyRequests({ navigation }) {
  const { me, contactReqs, myCompany } = useApp();
  if (me.verified !== 'Verified') return (
    <Screen><Banner icon="lock-closed-outline" title="Your company must be verified" body="Contact requests open once the NEXORA team verifies your company." /></Screen>
  );
  const group = (s) => contactReqs.filter((r) => s.includes(r.status));
  const open = (r) => navigation.navigate('EngineerProfile', { id: r.engineer_id });
  const Section = ({ title, rows, empty }) => (<>
    <Txt b s={16} style={{ marginTop: 16, marginBottom: 8 }}>{title} ({rows.length})</Txt>
    {rows.length === 0 && <Txt m>{empty}</Txt>}
    {rows.map((r) => (
      <Card key={r.id} onPress={() => open(r)}>
        <Row style={{ justifyContent: 'space-between' }}>
          <Txt b numberOfLines={1} style={{ flex: 1 }}>{r.engineer_name}</Txt>
          <Chip label={LABEL[r.status] || r.status} on={r.status === 'accepted'} />
        </Row>
        {!!(r.title || r.specialization) && <Txt m s={13} numberOfLines={1}>{[r.title, r.specialization].filter(Boolean).join(' · ')}</Txt>}
        <Txt m s={13}>Sent {fmtDate(r.created_at)}{r.status === 'pending' ? ' · expires ' + fmtDate(r.expires_at) : r.decided_at ? ' · ' + fmtDate(r.decided_at) : ''}</Txt>
        {r.status === 'accepted' && (!!r.phone || !!r.email) && (
          <View style={{ marginTop: 6 }}>
            {!!r.phone && <Txt>{r.phone}</Txt>}
            {!!r.email && <Txt m s={13}>{r.email}</Txt>}
            <Row>
              {!!r.phone && <Btn small outline title="Call" onPress={() => Linking.openURL('tel:' + r.phone)} style={{ marginRight: 6, marginTop: 6 }} />}
              {!!r.phone && <Btn small outline title="WhatsApp" onPress={() => Linking.openURL('https://wa.me/' + waNumber(r.phone))} style={{ marginRight: 6, marginTop: 6 }} />}
              {!!r.email && <Btn small outline title="Email" onPress={() => Linking.openURL('mailto:' + r.email)} style={{ marginTop: 6 }} />}
            </Row>
          </View>
        )}
      </Card>
    ))}
  </>);
  return (
    <Screen>
      {myCompany ? (
        <Card>
          <Txt b s={17}>{myCompany.name}</Txt>
          <Txt m s={13}>Credits: {myCompany.credits}{myCompany.plan ? ` · ${myCompany.plan.name}` : ''}</Txt>
          {myCompany.plan
            ? <Txt m s={13}>Requests today: {myCompany.requests_today}{myCompany.plan.limits?.daily_requests != null ? ' / ' + myCompany.plan.limits.daily_requests : ''} · waiting: {myCompany.requests_pending}</Txt>
            : <Txt m s={13}>Contact requests need an office subscription.</Txt>}
          <Btn small outline title="See plans" onPress={() => navigation.navigate('Plans')} style={{ marginTop: 8, alignSelf: 'flex-start' }} />
        </Card>
      ) : <EmptyState icon="business-outline" title="Company not set up" body="Your company is set up once your account is verified." />}
      <Section title="Waiting for an answer" rows={group(['pending'])} empty="No requests are waiting." />
      <Section title="Accepted" rows={group(['accepted'])} empty="No accepted requests yet." />
      <Section title="Declined or expired" rows={group(['declined', 'expired', 'withdrawn'])} empty="Nothing here." />
      <Txt m s={12} style={{ marginTop: 12 }}>To contact an engineer, open the Engineers directory, choose a profile and tap "طلب تواصل". A declined or expired request returns the credit.</Txt>
    </Screen>
  );
}
