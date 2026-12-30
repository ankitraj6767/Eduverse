// Translate platform-owned homepage text only. Branding and published content
// are authored by the school and do not declare a separate content language.
const english = {
  lang: 'en',
  workspace: 'School workspace',
  languageOptions: 'Homepage language',
  official: 'Official school page',
  welcome: 'Welcome to our school’s home on Eduverse. Staff and families with school access can sign in to the workspace.',
  actions: 'School actions',
  viewApplications: 'View open applications',
  openWorkspace: 'Open school workspace',
  unavailable: 'School website content is temporarily unavailable.',
  admission: 'Admissions',
  online: 'Online applications',
  open: 'Open applications',
  information: 'School information',
  details: 'Local details',
  timezone: 'Time zone',
  locale: 'Language region',
  powered: 'Powered by Eduverse',
  description: (name: string) => 'The public school page for ' + name,
  onThisPage: 'On this page',
  sections: { ABOUT: 'About', ADMISSIONS: 'Admissions', FAQ: 'Frequently asked questions' },
  admissionUnavailable: 'Online applications are temporarily unavailable.',
  admissionEmpty: 'No online application forms are currently open.',
  formCode: (code: string) => ' (form code ' + code + ')',
  catalogue: 'Browse all published forms',
  catalogueTitle: 'Published admission forms',
  applicationHome: 'School home',
  applicationSignIn: 'Sign in to apply',
  applicationVerifiedStatus: 'Check verified status only',
  backHome: 'Back to school home',
  programs: 'Academic programs',
  catalogueUnverified: 'This page of published forms could not be verified.',
  catalogueRetry: 'Retry this page',
  catalogueEnd: 'No more published forms.',
  catalogueNext: 'Next page of published forms',
  catalogueFirst: 'First page of published forms',
};

const hindi: typeof english = {
  lang: 'hi',
  workspace: 'स्कूल कार्यक्षेत्र',
  languageOptions: 'मुखपृष्ठ की भाषा',
  official: 'स्कूल का आधिकारिक पृष्ठ',
  welcome: 'Eduverse पर हमारे स्कूल के पृष्ठ में आपका स्वागत है। अधिकृत कर्मचारी और परिवार कार्यक्षेत्र में साइन इन कर सकते हैं।',
  actions: 'स्कूल के विकल्प',
  viewApplications: 'खुले आवेदन देखें',
  openWorkspace: 'स्कूल कार्यक्षेत्र खोलें',
  unavailable: 'स्कूल की वेबसाइट की सामग्री अभी उपलब्ध नहीं है।',
  admission: 'प्रवेश',
  online: 'ऑनलाइन आवेदन',
  open: 'खुले आवेदन',
  information: 'स्कूल की जानकारी',
  details: 'स्थानीय जानकारी',
  timezone: 'समय क्षेत्र',
  locale: 'भाषा और क्षेत्र',
  powered: 'Eduverse द्वारा संचालित',
  description: (name) => name + ' का सार्वजनिक स्कूल पृष्ठ',
  onThisPage: 'इस पृष्ठ पर',
  sections: { ABOUT: 'परिचय', ADMISSIONS: 'प्रवेश', FAQ: 'अक्सर पूछे जाने वाले प्रश्न' },
  admissionUnavailable: 'ऑनलाइन आवेदन अभी उपलब्ध नहीं हैं।',
  admissionEmpty: 'फ़िलहाल कोई ऑनलाइन आवेदन फ़ॉर्म खुला नहीं है।',
  formCode: (code) => ' (फ़ॉर्म कोड ' + code + ')',
  catalogue: 'सभी प्रकाशित फ़ॉर्म देखें',
  catalogueTitle: 'प्रकाशित प्रवेश फ़ॉर्म',
  applicationHome: 'स्कूल का मुखपृष्ठ',
  applicationSignIn: 'आवेदन करने के लिए साइन इन करें',
  applicationVerifiedStatus: 'केवल सत्यापित स्थिति देखें',
  backHome: 'स्कूल के मुखपृष्ठ पर लौटें',
  programs: 'शैक्षणिक कार्यक्रम',
  catalogueUnverified: 'प्रकाशित फ़ॉर्म के इस पृष्ठ की पुष्टि नहीं हो सकी।',
  catalogueRetry: 'इस पृष्ठ को फिर से लोड करें',
  catalogueEnd: 'और प्रकाशित फ़ॉर्म उपलब्ध नहीं हैं।',
  catalogueNext: 'प्रकाशित फ़ॉर्म का अगला पृष्ठ',
  catalogueFirst: 'प्रकाशित फ़ॉर्म का पहला पृष्ठ',
};

export type PublicSchoolCopy = typeof english;
export function publicSchoolCopy(locale = 'en'): PublicSchoolCopy {
  return locale.split('-')[0]?.toLowerCase() === 'hi' ? hindi : english;
}

// Only the published Hindi configuration offers a public language alternative.
export function publicHomepageLanguage(locale: string, requested: string | string[] | undefined) {
  const defaultCopy = publicSchoolCopy(locale);
  const canSwitch = defaultCopy.lang === 'hi';
  const englishOverride = canSwitch && requested === 'en';
  return { canSwitch, englishOverride, copy: englishOverride ? english : defaultCopy };
}
