// Prüft, was die App schickt – getrennt von index.ts, damit es sich ohne
// Netz und ohne Schlüssel testen lässt.

import { isKnownTask, type TaskName } from './prompts.ts';

export type Tone = 'locker' | 'neutral' | 'sachlich';

const TONES: readonly string[] = ['locker', 'neutral', 'sachlich'];

/**
 * Längste angenommene Eingabe. Eine lange Mail liegt bei wenigen tausend
 * Zeichen; darüber geht es nicht mehr um eine Formulierungshilfe, sondern um
 * unsere Rechnung.
 */
export const MAX_INPUT_LENGTH = 20_000;

export interface AiRequest {
  /** Aufgabentyp, z.B. "task.split". Kein Modellname, kein Anbieter. */
  task: TaskName;
  /** Freitext des Users bzw. der zusammengetragene Kontext. */
  input: string;
  /** Tonfall aus den Einstellungen. */
  tone: Tone;
}

export type ParsedRequest =
  | { ok: true; request: AiRequest }
  | { ok: false; status: number; message: string };

export function parseRequest(body: unknown): ParsedRequest {
  if (typeof body !== 'object' || body === null || Array.isArray(body)) {
    return { ok: false, status: 400, message: 'Ungültige Anfrage.' };
  }

  const { task, input, tone } = body as Record<string, unknown>;

  if (!isKnownTask(task)) {
    return { ok: false, status: 400, message: 'Unbekannte Aufgabe.' };
  }
  if (typeof input !== 'string' || input.trim().length === 0) {
    return { ok: false, status: 400, message: 'Feld "input" fehlt oder ist leer.' };
  }
  if (input.length > MAX_INPUT_LENGTH) {
    return { ok: false, status: 413, message: 'Der Text ist zu lang.' };
  }

  // Ein unbekannter Ton ist kein Grund abzulehnen – eine neuere App darf
  // einen mitbringen, den diese Funktion noch nicht kennt.
  const known = typeof tone === 'string' && TONES.includes(tone);
  return {
    ok: true,
    request: { task, input, tone: known ? (tone as Tone) : 'locker' },
  };
}

/** Eine Obergrenze aus der Umgebung, mit Rückfall bei Unsinn. */
export function readLimit(raw: string | undefined, fallback: number): number {
  const value = Number(raw);
  return Number.isInteger(value) && value > 0 ? value : fallback;
}
