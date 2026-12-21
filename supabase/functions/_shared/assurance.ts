// Ob ein Konto für eine heikle Aktion erst den zweiten Faktor zeigen muss
// (Konzept, Abschnitt 13: MFA bei sensiblen Aktionen).

interface Factor {
  status?: string;
}

/**
 * `token` muss bereits geprüft sein – hier wird es nur noch gelesen.
 *
 * Wer keinen zweiten Faktor eingerichtet hat, wird nie danach gefragt.
 */
export function needsSecondFactor(
  token: string,
  factors: Factor[] | undefined,
): boolean {
  const verified = (factors ?? []).some((factor) => factor.status === 'verified');
  return verified && assuranceLevel(token) !== 'aal2';
}

/** Die Stufe `aal` aus dem Token, oder `null`, wenn sie nicht lesbar ist. */
export function assuranceLevel(token: string): string | null {
  try {
    const part = token.split('.')[1].replace(/-/g, '+').replace(/_/g, '/');
    const padded = part.padEnd(Math.ceil(part.length / 4) * 4, '=');
    const claims = JSON.parse(atob(padded));
    return typeof claims?.aal === 'string' ? claims.aal : null;
  } catch {
    return null;
  }
}
