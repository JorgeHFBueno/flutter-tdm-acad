const test = require('node:test');
const assert = require('node:assert');
const { rankingMarks, bodyWeightOn } = require('./ranking');

const day = new Date(2026, 10, 30, 10);
const exercise = (over) => ({
  exerciseId: 'supino',
  exerciseName: 'Supino',
  isWarmup: false,
  status: 'completed',
  pesoCorporal: false,
  cardio: false,
  sets: [],
  ...over,
});
const session = (exercises, over = {}) => ({ date: day, status: 'completed', exercises, ...over });

test('best load, Epley and relative, same as the app', () => {
  const marks = rankingMarks(
    [session([exercise({ sets: [{ reps: 10, weightKg: 60 }, { reps: 6, weightKg: 70 }] })])],
    [{ date: new Date(2026, 10, 1), pesoKg: 80 }],
    new Map(),
  );
  assert.equal(marks.supino.carga.valor, 70);
  assert.ok(Math.abs(marks.supino.rm1.valor - 84) < 1e-9);
  assert.ok(Math.abs(marks.supino.relativa.valor - 70 / 80) < 1e-9);
});

test('warmup, skipped, bodyweight, cardio and unfinished sessions do not count', () => {
  const sets = [{ reps: 10, weightKg: 50 }];
  const marks = rankingMarks(
    [
      session([
        exercise({ exerciseId: 'a', isWarmup: true, sets }),
        exercise({ exerciseId: 'b', status: 'skipped', sets }),
        exercise({ exerciseId: 'c', pesoCorporal: true, sets }),
        exercise({ exerciseId: 'd', cardio: true, sets }),
      ]),
      session([exercise({ exerciseId: 'e', sets })], { status: 'inProgress' }),
      session([exercise({ exerciseId: 'f', sets })], { status: 'abandoned' }),
    ],
    [],
    new Map(),
  );
  assert.deepEqual(Object.keys(marks), []);
});

test('old sessions without id are matched by name; no weighing, no relative', () => {
  const marks = rankingMarks(
    [session([exercise({ exerciseId: null, exerciseName: 'Leg 45 ', sets: [{ reps: 8, weightKg: 200 }] })])],
    [],
    new Map([['leg 45', 'leg_45']]),
  );
  assert.equal(marks.leg_45.carga.valor, 200);
  assert.equal(marks.leg_45.relativa, undefined);
});

test('body weight: last up to the day, else the first', () => {
  const pesagens = [
    { date: new Date(2026, 10, 1), pesoKg: 82 },
    { date: new Date(2026, 10, 20), pesoKg: 80 },
  ];
  assert.equal(bodyWeightOn(new Date(2026, 10, 25), pesagens), 80);
  assert.equal(bodyWeightOn(new Date(2026, 10, 20, 18), pesagens), 80);
  assert.equal(bodyWeightOn(new Date(2026, 9, 1), pesagens), 82);
  assert.equal(bodyWeightOn(day, []), null);
});
