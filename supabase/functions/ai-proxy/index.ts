// Neurohelp KI-Proxy
//
// Bauvorgabe aus dem Konzept (Abschnitt 17):
//   - Die App redet NIE direkt mit einem KI-Anbieter.
//   - Die App kennt keinen Anbieter, sie kennt nur "die KI".
//   - Ein Anbieterwechsel darf KEINE App-Änderung erfordern.
//
// Die App schickt einen Aufgabentyp (`task`) und Kontext. Welches Modell
// welchen Anbieters das beantwortet, entscheidet ausschließlich diese Funktion.

import Anthropic from 'npm:@anthropic-ai/sdk@0.68.0';
import OpenAI from 'npm:openai@4.104.0';
import { createClient } from 'npm:@supabase/supabase-js@2.58.0';

import { corsHeaders, handlePreflight } from '../_shared/cors.ts';
import { SYSTEM_PROMPTS, type TaskName } from './prompts.ts';
import { parseRequest, readLimit, type Tone } from './request.ts';

type Provider = 'anthropic' | 'openai';

interface AiResponse {
  text: string;
}

const DEFAULT_PROVIDER = (Deno.env.get('AI_PROVIDER') ?? 'anthropic') as Provider;
const ANTHROPIC_MODEL = Deno.env.get('ANTHROPIC_MODEL') ?? 'claude-opus-5';
const OPENAI_MODEL = Deno.env.get('OPENAI_MODEL') ?? 'gpt-5';
const MAX_TOKENS = 8000;

// Die Kostenbremse, je Konto. Großzügig für jeden, der die App benutzt, und
// eng genug, dass ein einzelnes Konto keine Rechnung erzeugen kann.
const MAX_PER_HOUR = readLimit(Deno.env.get('AI_MAX_PER_HOUR'), 40);
const MAX_PER_DAY = readLimit(Deno.env.get('AI_MAX_PER_DAY'), 150);

const TONE_HINTS: Record<Tone, string> = {
  locker: 'Schreibe locker und kumpelhaft, wie ein Freund bei WhatsApp.',
  neutral: 'Schreibe freundlich und neutral.',
  sachlich: 'Schreibe knapp und sachlich, ohne Ausschmückung.',
};

Deno.serve(async (req: Request): Promise<Response> => {
  const preflight = handlePreflight(req);
  if (preflight) return preflight;

  if (req.method !== 'POST') {
    return jsonError(405, 'Nur POST wird unterstützt.');
  }

  let raw: unknown;
  try {
    raw = await req.json();
  } catch {
    return jsonError(400, 'Ungültiges JSON.');
  }

  const parsed = parseRequest(raw);
  if (!parsed.ok) return jsonError(parsed.status, parsed.message);
  const body = parsed.request;

  // `verify_jwt` lässt auch den öffentlichen Schlüssel der App durch – der
  // ist ein gültiges Token, nur ohne Person dahinter. Deshalb hier noch
  // einmal: Wer fragt da?
  let allowed: boolean;
  try {
    const userId = await callerId(req);
    if (userId === null) {
      return jsonError(401, 'Ohne Anmeldung geht das nicht.');
    }
    allowed = await consumeQuota(userId);
  } catch (error) {
    // Im Zweifel nicht fragen: Die App kommt ohne KI aus, eine Bremse, die
    // bei jeder Störung aufgeht, ist keine.
    console.error('Kostenbremse nicht erreichbar', {
      error: error instanceof Error ? error.message : String(error),
    });
    return jsonError(503, 'Die KI ist gerade nicht erreichbar.');
  }
  if (!allowed) {
    return jsonError(429, 'Für den Moment waren das viele Anfragen.');
  }

  const system = buildSystemPrompt(body.task, body.tone);

  try {
    const text = DEFAULT_PROVIDER === 'openai'
      ? await callOpenAi(system, body.input)
      : await callAnthropic(system, body.input);

    return jsonOk({ text });
  } catch (error) {
    console.error('ai-proxy fehlgeschlagen', {
      task: body.task,
      provider: DEFAULT_PROVIDER,
      error: error instanceof Error ? error.message : String(error),
    });
    return jsonError(502, 'Die KI ist gerade nicht erreichbar.');
  }
});

function adminClient() {
  return createClient(
    requireEnv('SUPABASE_URL'),
    requireEnv('SUPABASE_SERVICE_ROLE_KEY'),
    { auth: { persistSession: false, autoRefreshToken: false } },
  );
}

/** Die Id des angemeldeten Users, oder `null`, wenn keiner dahintersteht. */
async function callerId(req: Request): Promise<string | null> {
  const token = req.headers.get('Authorization')?.replace(/^Bearer\s+/i, '');
  if (!token) return null;

  const { data, error } = await adminClient().auth.getUser(token);
  return error ? null : data.user?.id ?? null;
}

/** Zählt die Anfrage mit und sagt, ob sie noch im Rahmen ist. */
async function consumeQuota(userId: string): Promise<boolean> {
  const { data, error } = await adminClient().rpc('consume_ai_quota', {
    p_user_id: userId,
    p_per_hour: MAX_PER_HOUR,
    p_per_day: MAX_PER_DAY,
  });
  if (error) throw new Error(error.message);
  return data === true;
}

function buildSystemPrompt(task: TaskName, tone: Tone): string {
  return [
    SYSTEM_PROMPTS.base,
    TONE_HINTS[tone],
    SYSTEM_PROMPTS.tasks[task],
  ].join('\n\n');
}

async function callAnthropic(system: string, input: string): Promise<string> {
  const client = new Anthropic({ apiKey: requireEnv('ANTHROPIC_API_KEY') });

  const response = await client.messages.create({
    model: ANTHROPIC_MODEL,
    max_tokens: MAX_TOKENS,
    system,
    messages: [{ role: 'user', content: input }],
  });

  // Sicherheitsklassifizierer können ablehnen – das ist ein HTTP 200 mit
  // leerem bzw. unvollständigem content. Vor dem Auslesen prüfen.
  if (response.stop_reason === 'refusal') {
    throw new Error('Anfrage wurde vom Anbieter abgelehnt.');
  }

  const text = response.content
    .filter((block): block is Anthropic.TextBlock => block.type === 'text')
    .map((block) => block.text)
    .join('')
    .trim();

  if (text.length === 0) {
    throw new Error('Leere Antwort vom Anbieter.');
  }
  return text;
}

async function callOpenAi(system: string, input: string): Promise<string> {
  const client = new OpenAI({ apiKey: requireEnv('OPENAI_API_KEY') });

  const response = await client.chat.completions.create({
    model: OPENAI_MODEL,
    max_completion_tokens: MAX_TOKENS,
    messages: [
      { role: 'system', content: system },
      { role: 'user', content: input },
    ],
  });

  const text = response.choices[0]?.message?.content?.trim() ?? '';
  if (text.length === 0) {
    throw new Error('Leere Antwort vom Anbieter.');
  }
  return text;
}

function requireEnv(name: string): string {
  const value = Deno.env.get(name);
  if (!value) {
    throw new Error(`Umgebungsvariable ${name} ist nicht gesetzt.`);
  }
  return value;
}

function jsonOk(payload: AiResponse): Response {
  return new Response(JSON.stringify(payload), {
    status: 200,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

function jsonError(status: number, message: string): Response {
  return new Response(JSON.stringify({ error: message }), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}
