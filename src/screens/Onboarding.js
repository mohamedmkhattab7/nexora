import React, { useRef, useState } from 'react';
import { View, ScrollView, useWindowDimensions, TouchableOpacity } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { Txt, Btn, Logo } from '../ui';
import { useTheme } from '../theme';

const SLIDES = [
  { icon: 'briefcase-outline', title: 'Your next job is looking for you.',
    body: "Share what you're good at, and we bring the jobs that match. Save a search, and we'll tell you when one arrives." },
  { icon: 'briefcase', check: true, title: 'Skip the noise. Meet real engineers.',
    body: 'Search verified engineers, read their CVs as they were when they applied, and reach out by phone, email or WhatsApp.' },
  { icon: 'business-outline', title: 'Where engineers and employers meet.',
    body: 'You decide what to share. They decide who to meet. No middlemen, no lost CVs, just a direct line.' },
];

// Shown once on first launch. The flag is saved on the device by App.js.
export function Onboarding({ onDone }) {
  const { t } = useTheme();
  const { width } = useWindowDimensions();
  const scroller = useRef(null);
  const [index, setIndex] = useState(0);
  const last = index === SLIDES.length - 1;
  const goTo = (i) => {
    scroller.current?.scrollTo({ x: i * width, animated: true });
    setIndex(i);
  };
  return (
    <View style={{ flex: 1, backgroundColor: t.bg, paddingTop: 60, paddingBottom: 30 }}>
      <View style={{ alignItems: 'center' }}><Logo size={60} /></View>
      <ScrollView ref={scroller} horizontal pagingEnabled showsHorizontalScrollIndicator={false}
        onMomentumScrollEnd={(e) => setIndex(Math.round(e.nativeEvent.contentOffset.x / width))}
        style={{ flex: 1, marginTop: 24 }}>
        {SLIDES.map((s) => (
          <View key={s.title} style={{ width, paddingHorizontal: 32, justifyContent: 'center' }}>
            <View style={{ alignItems: 'center', marginBottom: 24 }}>
              <View style={{ width: 120, height: 120, borderRadius: 60, backgroundColor: t.card, alignItems: 'center', justifyContent: 'center', borderWidth: 1, borderColor: t.y }}>
                <Ionicons name={s.icon} size={56} color={t.y} />
                {s.check && <View style={{ position: 'absolute', right: 12, bottom: 12, backgroundColor: t.card, borderRadius: 13 }}>
                  <Ionicons name="checkmark-circle" size={26} color={t.y} /></View>}
              </View>
            </View>
            <Txt b s={22} style={{ textAlign: 'center' }}>{s.title}</Txt>
            <Txt m s={15} style={{ textAlign: 'center', marginTop: 12, lineHeight: 22 }}>{s.body}</Txt>
          </View>
        ))}
      </ScrollView>
      <View style={{ flexDirection: 'row', justifyContent: 'center', marginVertical: 16 }}>
        {SLIDES.map((_, i) => (
          <TouchableOpacity key={i} onPress={() => goTo(i)}>
            <View style={{ width: i === index ? 22 : 8, height: 8, borderRadius: 4, marginHorizontal: 4,
              backgroundColor: i === index ? t.y : t.bd }} />
          </TouchableOpacity>
        ))}
      </View>
      <View style={{ paddingHorizontal: 24 }}>
        <Btn title={last ? 'Get started' : 'Next'} onPress={() => (last ? onDone() : goTo(index + 1))} />
        {!last && <TouchableOpacity onPress={onDone} style={{ alignItems: 'center', padding: 12 }}>
          <Txt m>Skip</Txt>
        </TouchableOpacity>}
      </View>
    </View>
  );
}
