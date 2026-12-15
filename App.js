import React from 'react';
import { View, ActivityIndicator } from 'react-native';
import { StatusBar } from 'expo-status-bar';
import { NavigationContainer } from '@react-navigation/native';
import { createNativeStackNavigator } from '@react-navigation/native-stack';
import { createBottomTabNavigator } from '@react-navigation/bottom-tabs';
import { Ionicons } from '@expo/vector-icons';
import { ThemeProvider, useTheme } from './src/theme';
import AsyncStorage from '@react-native-async-storage/async-storage';
import { Onboarding } from './src/screens/Onboarding';
import { JobMatches, TeamPost } from './src/screens/Team';
import { Txt, Btn } from './src/ui';
import { AppProvider, useApp } from './src/store';
import { Welcome, Login, Role, Register } from './src/screens/Auth';
import { Home, People, Jobs, JobDetail, EngineerProfile, Profile, MyApplications, Notifications, SavedJobs } from './src/screens/Main';
import { MyJobs, PostJob, Applicants, EditJob } from './src/screens/HR';
import { EditProfile, Privacy, Verify } from './src/screens/Settings';
import { AdminTools, AdminPlans } from './src/screens/AdminTools';
import { SavedSearches, CompanyPage, ResetPassword } from './src/screens/Extras';
import { ContactRequests, CompanyRequests } from './src/screens/Requests';
import { MyCompany, Plans, Archive } from './src/screens/Company';
import { MyPortfolio, MyExperience } from './src/screens/Career';
import { AdminDashboard } from './src/screens/Admin';

const Stack = createNativeStackNavigator();
const Tab = createBottomTabNavigator();

function tabs(items) {
  return function T() {
    const { t } = useTheme();
    return (
      <Tab.Navigator screenOptions={({ route }) => ({
        headerShown: false,
        tabBarActiveTintColor: t.y, tabBarInactiveTintColor: t.mut,
        tabBarStyle: { backgroundColor: t.card, borderTopColor: t.bd, height: 62, paddingBottom: 8, paddingTop: 6 },
        tabBarIcon: ({ color, size }) => <Ionicons name={items.find(i => i[0] === route.name)[2]} size={size} color={color} />,
      })}>
        {items.map(([n, c]) => <Tab.Screen key={n} name={n} component={c} />)}
      </Tab.Navigator>
    );
  };
}
const UserTabs = tabs([['Home', Home, 'home'], ['People', People, 'people'], ['Jobs', Jobs, 'briefcase'], ['Profile', Profile, 'person']]);
const AdminTabs = tabs([['Dashboard', AdminDashboard, 'grid'], ['Profile', Profile, 'person']]);

// First launch: shown while the session and the data load. After 8 seconds it says so and offers "Try again".
function Booting() {
  const { t } = useTheme();
  const { retryBoot } = useApp();
  const [slow, setSlow] = React.useState(false);
  const [busy, setBusy] = React.useState(false);
  React.useEffect(() => { const h = setTimeout(() => setSlow(true), 8000); return () => clearTimeout(h); }, []);
  const again = async () => { setBusy(true); await retryBoot(); setBusy(false); setSlow(false); };
  return (
    <View style={{ flex: 1, alignItems: 'center', justifyContent: 'center', backgroundColor: t.bg, padding: 24 }}>
      <ActivityIndicator color={t.y} size="large" />
      <Txt m style={{ marginTop: 12, textAlign: 'center' }}>Preparing your account…</Txt>
      {slow && <>
        <Txt m s={13} style={{ marginTop: 10, textAlign: 'center' }}>Loading is slower than usual. Check your connection and try again.</Txt>
        <Btn small outline title={busy ? 'Please wait...' : 'Try again'} onPress={busy ? undefined : again} style={{ marginTop: 12 }} />
      </>}
    </View>
  );
}

function Root() {
  const { t } = useTheme();
  const { me, ready, logout } = useApp();
  // onboarding: shown once per device (flag kept in AsyncStorage)
  const [onboarded, setOnboarded] = React.useState(null);
  React.useEffect(() => {
    AsyncStorage.getItem('nexora_onboarded').then((v) => setOnboarded(!!v));
  }, []);
  const finishOnboarding = async () => {
    await AsyncStorage.setItem('nexora_onboarded', '1');
    setOnboarded(true);
  };
  if (!ready || onboarded === null) return <Booting />;
  if (me?.suspended) return (
    <View style={{ flex: 1, justifyContent: 'center', padding: 24, backgroundColor: t.bg }}>
      <Txt b s={18}>Account suspended</Txt>
      <Txt m style={{ marginTop: 8 }}>Your account has been suspended. Please contact the NEXORA team.</Txt>
      <Btn title="Logout" outline onPress={logout} />
    </View>
  );
  if (!me && onboarded === false) return <Onboarding onDone={finishOnboarding} />;
  return (
    <NavigationContainer linking={{ prefixes: ['nexora://'], config: { screens: { JobDetail: 'job/:id' } } }}>
      <StatusBar style={t.dark ? 'light' : 'dark'} />
      <Stack.Navigator screenOptions={{ headerStyle: { backgroundColor: t.bg }, headerTintColor: t.tx, contentStyle: { backgroundColor: t.bg } }}>
        {!me ? (
          <>
            <Stack.Screen name="Welcome" component={Welcome} options={{ headerShown: false }} />
            <Stack.Screen name="Login" component={Login} options={{ title: '' }} />
            <Stack.Screen name="ResetPassword" component={ResetPassword} options={{ title: 'Reset password' }} />
            <Stack.Screen name="Role" component={Role} options={{ title: '' }} />
            <Stack.Screen name="Register" component={Register} options={{ title: 'Create account' }} />
            <Stack.Screen name="Privacy" component={Privacy} options={{ title: 'Privacy policy' }} />
          </>
        ) : (
          <>
            <Stack.Screen name="Main" component={me.role === 'admin' ? AdminTabs : UserTabs} options={{ headerShown: false }} />
            <Stack.Screen name="JobDetail" component={JobDetail} options={{ title: 'Job Details' }} />
            <Stack.Screen name="EngineerProfile" component={EngineerProfile} options={{ title: 'Engineer Profile' }} />
            <Stack.Screen name="MyApplications" component={MyApplications} options={{ title: 'My Applications' }} />
            <Stack.Screen name="Notifications" component={Notifications} />
            <Stack.Screen name="SavedJobs" component={SavedJobs} options={{ title: 'Saved jobs' }} />
            <Stack.Screen name="MyJobs" component={MyJobs} options={{ title: 'My Jobs' }} />
            <Stack.Screen name="PostJob" component={PostJob} options={{ title: 'Post a Job' }} />
            <Stack.Screen name="Applicants" component={Applicants} />
            <Stack.Screen name="MyPortfolio" component={MyPortfolio} options={{ title: 'My Portfolio' }} />
            <Stack.Screen name="MyExperience" component={MyExperience} options={{ title: 'Experience & Education' }} />
            <Stack.Screen name="EditProfile" component={EditProfile} options={{ title: 'Edit profile' }} />
            <Stack.Screen name="Privacy" component={Privacy} options={{ title: 'Privacy policy' }} />
            <Stack.Screen name="AdminTools" component={AdminTools} options={{ title: 'Business & users' }} />
            <Stack.Screen name="EditJob" component={EditJob} options={{ title: 'Edit job' }} />
            <Stack.Screen name="SavedSearches" component={SavedSearches} options={{ title: 'Saved searches' }} />
            <Stack.Screen name="CompanyPage" component={CompanyPage} options={{ title: 'Company' }} />
            <Stack.Screen name="Verify" component={Verify} options={{ title: 'Verify your account' }} />
            <Stack.Screen name="ContactRequests" component={ContactRequests} options={{ title: 'Contact requests' }} />
            <Stack.Screen name="CompanyRequests" component={CompanyRequests} options={{ title: 'Contact requests sent' }} />
            <Stack.Screen name="MyCompany" component={MyCompany} options={{ title: 'My company' }} />
            <Stack.Screen name="Plans" component={Plans} options={{ title: 'Plans' }} />
            <Stack.Screen name="Archive" component={Archive} options={{ title: 'Archive' }} />
            <Stack.Screen name="JobMatches" component={JobMatches} options={{ title: 'Matching engineers' }} />
            <Stack.Screen name="TeamPost" component={TeamPost} options={{ title: 'Post for my team' }} />
            <Stack.Screen name="AdminPlans" component={AdminPlans} options={{ title: 'Plans & credits' }} />
          </>
        )}
      </Stack.Navigator>
    </NavigationContainer>
  );
}
export default function App() {
  return <ThemeProvider><AppProvider><Root /></AppProvider></ThemeProvider>;
}
