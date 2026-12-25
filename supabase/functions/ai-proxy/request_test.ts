import { MAX_INPUT_LENGTH, parseRequest, readLimit } from './request.ts';

function equal(actual: unknown, expected: unknown): void {
  if (actual !== expected) {
    throw new Error(`Erwartet: ${expected}, bekommen: ${actual}`);
  }
}

function status(body: unknown): number {
  const parsed = parseRequest(body);
  return parsed.ok ? 200 : parsed.status;
}

Deno.test('nimmt eine gewöhnliche Anfrage an', () => {
  equal(status({ task: 'task.split', input: 'Umzug', tone: 'neutral' }), 200);
});

Deno.test('lehnt null, Listen und Text als Anfrage ab', () => {
  equal(status(null), 400);
  equal(status([]), 400);
  equal(status('task.split'), 400);
});

Deno.test('kennt nur die eigenen Aufgaben', () => {
  equal(status({ task: 'toString', input: 'x' }), 400);
  equal(status({ input: 'x' }), 400);
});

Deno.test('begrenzt die Länge', () => {
  const task = 'task.split';
  equal(status({ task, input: 'x'.repeat(MAX_INPUT_LENGTH) }), 200);
  equal(status({ task, input: 'x'.repeat(MAX_INPUT_LENGTH + 1) }), 413);
});

Deno.test('ein unbekannter Ton wird zum Standard', () => {
  for (const tone of ['__proto__', 7, undefined]) {
    const parsed = parseRequest({ task: 'task.split', input: 'x', tone });
    equal(parsed.ok && parsed.request.tone, 'locker');
  }
});

Deno.test('unsinnige Obergrenzen fallen auf den Standard zurück', () => {
  equal(readLimit(undefined, 30), 30);
  equal(readLimit('', 30), 30);
  equal(readLimit('-1', 30), 30);
  equal(readLimit('abc', 30), 30);
  equal(readLimit('12', 30), 12);
});
