import { assuranceLevel, needsSecondFactor } from './assurance.ts';

function equal(actual: unknown, expected: unknown): void {
  if (actual !== expected) {
    throw new Error(`Erwartet: ${expected}, bekommen: ${actual}`);
  }
}

function token(claims: unknown): string {
  const body = btoa(JSON.stringify(claims))
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/, '');
  return `kopf.${body}.unterschrift`;
}

const verified = [{ status: 'verified' }];

Deno.test('ohne zweiten Faktor wird nie gefragt', () => {
  equal(needsSecondFactor(token({ aal: 'aal1' }), []), false);
  equal(needsSecondFactor(token({ aal: 'aal1' }), undefined), false);
});

Deno.test('eine abgebrochene Einrichtung zählt nicht', () => {
  equal(needsSecondFactor(token({ aal: 'aal1' }), [{ status: 'unverified' }]), false);
});

Deno.test('mit zweitem Faktor reicht das Passwort allein nicht', () => {
  equal(needsSecondFactor(token({ aal: 'aal1' }), verified), true);
  equal(needsSecondFactor(token({ aal: 'aal2' }), verified), false);
});

Deno.test('ein unlesbares Token gilt nicht als bestätigt', () => {
  equal(assuranceLevel('kaputt'), null);
  equal(needsSecondFactor('kaputt', verified), true);
});
