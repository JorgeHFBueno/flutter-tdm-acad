// Pure metric calculations for the weekly/monthly/overall reports.
// Numbers are computed here so the written analysis never does arithmetic.

const DAY_MS = 24 * 60 * 60 * 1000;

const EFFORT_ALIASES = { certo: 'adequate', leve: 'light', fadiga: 'high_fatigue' };
// Why a machine was left undone; "substituida" means another machine was chosen.
const SKIP_REASONS = { skipped_fatigue: 'fadiga', skipped_time: 'tempo', skipped_replaced: 'substituida' };
const INCREASE_TYPES = new Set([
  'weight_increased',
  'sets_increased',
  'repetitions_increased',
]);

// An event with no previous value is the initial setup of the machine, not progress.
const isRealIncrease = (e) =>
  INCREASE_TYPES.has(e.type) && !e.voided && e.occurredAt && e.previousValue !== null;

function round(value, digits = 1) {
  const factor = 10 ** digits;
  return Math.round(value * factor) / factor;
}

function dateKey(date) {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

function startOfDay(date) {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate());
}

/** Monday 00:00 to next Monday 00:00 (local time) of the week containing ref. */
function weekRange(ref) {
  const day = startOfDay(ref);
  const offset = (day.getDay() + 6) % 7; // Monday = 0
  const start = new Date(day.getFullYear(), day.getMonth(), day.getDate() - offset);
  const end = new Date(start.getFullYear(), start.getMonth(), start.getDate() + 7);
  return { start, end };
}

/** Calendar month before the month of ref. */
function previousMonthRange(ref) {
  const start = new Date(ref.getFullYear(), ref.getMonth() - 1, 1);
  const end = new Date(ref.getFullYear(), ref.getMonth(), 1);
  return { start, end };
}

/** The monthly + overall reports run on the first Sunday of the month. */
function isFirstSundayOfMonth(date) {
  return date.getDay() === 0 && date.getDate() <= 7;
}

function estimatedOneRepMax(set) {
  if (set.weightKg <= 0 || set.reps <= 0) return 0;
  return set.weightKg * (1 + set.reps / 30); // Epley
}

function normalizeEffort(value) {
  if (!value) return null;
  return EFFORT_ALIASES[value] || value;
}

// By name: old sessions used different IDs for the same machine.
function exerciseKey(exercise) {
  const name = (exercise.exerciseName || '').trim().toLowerCase();
  return name ? `nome:${name}` : (exercise.exerciseId || '').trim();
}

function workSets(exercise) {
  return (exercise.sets || []).filter((set) => set.reps > 0);
}

function inRange(date, range) {
  return date >= range.start && date < range.end;
}

/** Sessions that count for reports: finished and dated. */
function finishedSessions(sessions) {
  return sessions
    .filter((s) => s.date && s.status !== 'inProgress' && s.status !== 'abandoned')
    .sort((a, b) => a.date - b.date);
}

function summarizeExerciseHistory(sessions) {
  // Best set per exercise per session, in chronological order.
  const byExercise = new Map();
  for (const session of sessions) {
    for (const exercise of session.exercises || []) {
      if (exercise.isWarmup) continue;
      const sets = workSets(exercise);
      if (sets.length === 0) continue;
      const key = exerciseKey(exercise);
      if (!byExercise.has(key)) {
        byExercise.set(key, {
          key,
          name: exercise.exerciseName,
          category: exercise.category || null,
          cargaPorLado: false,
          pesoCorporal: false,
          entries: [],
        });
      }
      const item = byExercise.get(key);
      item.name = exercise.exerciseName || item.name;
      item.category = exercise.category || item.category;
      item.cargaPorLado = item.cargaPorLado || exercise.cargaPorLado === true;
      item.pesoCorporal = item.pesoCorporal || exercise.pesoCorporal === true;
      item.entries.push({
        date: session.date,
        maxWeightKg: Math.max(...sets.map((s) => s.weightKg)),
        bestE1rm: Math.max(...sets.map(estimatedOneRepMax)),
        volume: sets.reduce((sum, s) => sum + s.reps * s.weightKg, 0),
        sets: sets.length,
        reps: sets.reduce((sum, s) => sum + s.reps, 0),
      });
    }
  }
  return byExercise;
}

// --- Body profile -----------------------------------------------------------
// profile = { nascimento: 'AAAA-MM-DD', alturaM, sexo, objetivo, pesagens: [{ date, pesoKg }] }

/** Latest weighing on or before [date]; the first one if all are later. */
function weightAt(profile, date) {
  const list = (profile && profile.pesagens) || [];
  if (!list.length) return null;
  let found = null;
  for (const p of list) if (p.date <= date) found = p;
  return found || list[0];
}

function ageAt(birth, date) {
  if (!birth) return null;
  const [y, mo, d] = birth.split('-').map(Number);
  let age = date.getFullYear() - y;
  if (date.getMonth() + 1 < mo || (date.getMonth() + 1 === mo && date.getDate() < d)) age -= 1;
  return age;
}

/** Profile as of [date], for the report JSON. */
function profileSummary(profile, date) {
  if (!profile) return null;
  const weight = weightAt(profile, date);
  const first = (profile.pesagens || [])[0];
  return {
    idade: ageAt(profile.nascimento, date),
    alturaM: profile.alturaM ?? null,
    sexo: profile.sexo ?? null,
    objetivo: profile.objetivo ?? null,
    pesoKg: weight ? weight.pesoKg : null,
    pesoData: weight ? dateKey(weight.date) : null,
    imc: weight && profile.alturaM ? round(weight.pesoKg / profile.alturaM ** 2) : null,
    variacaoPesoKg: weight && first && first !== weight ? round(weight.pesoKg - first.pesoKg) : null,
    primeiraPesagem: first ? dateKey(first.date) : null,
  };
}

/** Approximate MET for a cardio activity (Compendium of Physical Activities). */
function cardioMet(name, kmh) {
  const n = String(name).toLowerCase();
  if (n.includes('bicicleta')) {
    if (n.includes('máquina') || n.includes('maquina') || !kmh) return 6.8;
    return kmh < 16 ? 4 : kmh < 19 ? 6.8 : kmh < 22 ? 8 : 10;
  }
  if (!kmh) return 3.5;
  if (kmh < 4.8) return 3;
  if (kmh < 5.6) return 3.5;
  if (kmh < 6.4) return 4.3;
  if (kmh < 8) return 5;
  if (kmh < 9.7) return 8.3;
  if (kmh < 11.3) return 9.8;
  return 11;
}

/** Estimated kcal: MET x body weight x hours. */
function cardioKcal(entry, pesoKg) {
  if (!pesoKg || !(entry.minutos > 0)) return null;
  const kmh = entry.km > 0 ? entry.km / (entry.minutos / 60) : null;
  return Math.round(cardioMet(entry.nome, kmh) * pesoKg * (entry.minutos / 60));
}

/**
 * Adds what the body weight makes measurable: relative strength (load / body
 * weight) and, for bodyweight exercises, the volume moved (reps x body weight).
 */
function withBodyWeight(exercicios, pesoKg) {
  if (!pesoKg) return exercicios;
  return exercicios.map((e) => (e.pesoCorporal
    ? { ...e, volumePesoCorporalKg: round((e.repeticoes || 0) * pesoKg) }
    : { ...e, cargaRelativa: round(e.cargaMaximaKg / pesoKg, 2) }));
}

/** Pace "m:ss" per km from total minutes and km, or null. */
function pace(minutes, km) {
  if (!(minutes > 0) || !(km > 0)) return null;
  const seconds = Math.round((minutes * 60) / km);
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
}

/** Cardio entries (minutes and km) of one session. */
function cardioEntries(session) {
  return (session.exercises || [])
    .filter((e) => e.cardio && !e.isWarmup)
    .flatMap((e) => (e.sets || []).map((s) => ({
      date: session.date,
      nome: e.exerciseName,
      minutos: s.durationMinutes || 0,
      km: s.distanceKm || 0,
    })))
    .filter((e) => e.minutos > 0 || e.km > 0);
}

/** Cardio is kept apart from the kg volume: sessions, minutes, km and pace. */
function cardioSummary(sessions, profile = null) {
  const byName = new Map();
  let count = 0;
  for (const session of sessions) {
    const entries = cardioEntries(session);
    if (entries.length) count += 1;
    for (const e of entries) {
      const item = byName.get(e.nome) || { nome: e.nome, sessoes: 0, minutos: 0, km: 0, minutosComKm: 0, kmComMinutos: 0, kcal: null };
      const kcal = cardioKcal(e, weightAt(profile, e.date)?.pesoKg);
      if (kcal != null) item.kcal = (item.kcal || 0) + kcal;
      item.sessoes += 1;
      item.minutos += e.minutos;
      item.km += e.km;
      if (e.minutos > 0 && e.km > 0) {
        item.minutosComKm += e.minutos;
        item.kmComMinutos += e.km;
      }
      byName.set(e.nome, item);
    }
  }
  const atividades = [...byName.values()].map((i) => ({
    nome: i.nome,
    sessoes: i.sessoes,
    minutos: round(i.minutos),
    km: round(i.km, 2),
    ritmoMinPorKm: pace(i.minutosComKm, i.kmComMinutos),
    ...(i.kcal != null && { kcalEstimadas: i.kcal }),
  }));
  const kcal = atividades.filter((a) => a.kcalEstimadas != null);
  return {
    sessoes: count,
    minutos: round(atividades.reduce((t, a) => t + a.minutos, 0)),
    km: round(atividades.reduce((t, a) => t + a.km, 0), 2),
    ...(kcal.length && { kcalEstimadas: kcal.reduce((t, a) => t + a.kcalEstimadas, 0) }),
    atividades,
  };
}

function periodTotals(sessions) {
  let volume = 0;
  let sets = 0;
  let reps = 0;
  const days = new Set();
  for (const session of sessions) {
    days.add(dateKey(session.date));
    for (const exercise of session.exercises || []) {
      if (exercise.isWarmup) continue;
      for (const set of workSets(exercise)) {
        volume += set.reps * set.weightKg;
        sets += 1;
        reps += set.reps;
      }
    }
  }
  return {
    sessoes: sessions.length,
    diasTreinados: days.size,
    volumeKg: round(volume),
    series: sets,
    repeticoes: reps,
  };
}

/** Machines of a session in the order they were finished (cardio left out). */
function finishedInOrder(session) {
  return (session.exercises || [])
    .filter((e) => !e.isWarmup && !e.cardio && e.completedAt && workSets(e).length)
    .sort((a, b) => a.completedAt - b.completedAt);
}

/**
 * Finish order of one session, each machine next to its previous time, to tell
 * fatigue from what came before in the workout. Null for sessions saved before
 * the app recorded finish times. [history] is sorted by date.
 */
function finishOrder(session, history) {
  const ordered = finishedInOrder(session);
  if (!ordered.length) return null;
  const summary = (e) => {
    const sets = workSets(e);
    return {
      series: sets.map((s) => `${s.reps}x${s.weightKg}`).join(', '),
      repeticoes: sets.reduce((sum, s) => sum + s.reps, 0),
      volumeKg: round(sets.reduce((sum, s) => sum + s.reps * s.weightKg, 0)),
    };
  };
  const previousTime = (exercise) => {
    const key = exerciseKey(exercise);
    for (let i = history.length - 1; i >= 0; i--) {
      const past = history[i];
      if (past.date >= session.date) continue;
      const found = (past.exercises || []).find(
        (e) => !e.isWarmup && workSets(e).length && exerciseKey(e) === key,
      );
      if (!found) continue;
      const position = finishedInOrder(past).indexOf(found);
      return {
        data: dateKey(past.date),
        posicao: position < 0 ? null : position + 1,
        ...summary(found),
        percepcao: normalizeEffort(found.perceivedEffort),
      };
    }
    return null;
  };
  return ordered.map((e, index) => {
    const atual = summary(e);
    const anterior = previousTime(e);
    const partner = e.biSetWith && ordered.find((o) => o.exerciseId === e.biSetWith);
    return {
      posicao: index + 1,
      nome: e.exerciseName,
      categoria: e.category || null,
      ...(e.cargaPorLado && { cargaPorLado: true }),
      ...(e.pesoCorporal && { pesoCorporal: true }),
      ...(partner && { biSetCom: partner.exerciseName }),
      ...atual,
      percepcao: normalizeEffort(e.perceivedEffort),
      vezAnterior: anterior,
      ...(anterior && {
        variacaoRepeticoesPercentual: percentChange(atual.repeticoes, anterior.repeticoes),
        variacaoVolumePercentual: percentChange(atual.volumeKg, anterior.volumeKg),
      }),
    };
  });
}

function percentChange(current, previous) {
  if (!previous) return null;
  return round(((current - previous) / previous) * 100);
}

/**
 * Metrics for one period plus a comparison with [previousRange].
 * [sessions] is the full history so records and "new" exercises are real.
 */
function computePeriodMetrics({ sessions, events = [], range, previousRange, profile = null }) {
  const history = finishedSessions(sessions);
  const current = history.filter((s) => inRange(s.date, range));
  const before = history.filter((s) => s.date < range.start);
  const previous = previousRange
    ? history.filter((s) => inRange(s.date, previousRange))
    : [];

  const totals = periodTotals(current);
  const previousTotals = previousRange ? periodTotals(previous) : null;

  const effort = {};
  let warmupDone = 0;
  let warmupSkipped = 0;
  const byCategory = {};
  const notDone = { fadiga: [], tempo: [], substituida: [], semMotivo: [] };
  for (const session of current) {
    // Cardio-only sessions have no warmup to count.
    const cardioOnly = (session.exercises || []).every((e) => e.isWarmup || e.cardio);
    for (const exercise of session.exercises || []) {
      if (exercise.isWarmup && cardioOnly) continue;
      if (exercise.isWarmup) {
        if (exercise.status === 'skipped') warmupSkipped += 1;
        else if (workSets(exercise).length > 0) warmupDone += 1;
        continue;
      }
      // Unchosen cardio options are not a signal: skip them entirely.
      if (exercise.cardio && exercise.perceivedEffort === 'skipped_replaced') continue;
      const normalized = normalizeEffort(exercise.perceivedEffort);
      if (normalized) effort[normalized] = (effort[normalized] || 0) + 1;
      const skippedByEffort = String(exercise.perceivedEffort || '').startsWith('skipped_');
      if (exercise.status === 'skipped' || (skippedByEffort && workSets(exercise).length === 0)) {
        notDone[SKIP_REASONS[exercise.perceivedEffort] || 'semMotivo'].push(exercise.exerciseName);
      }
      const category = exercise.category || 'sem categoria';
      const sets = workSets(exercise);
      if (!byCategory[category]) byCategory[category] = { series: 0, volumeKg: 0 };
      byCategory[category].series += sets.length;
      byCategory[category].volumeKg += sets.reduce((sum, s) => sum + s.reps * s.weightKg, 0);
    }
  }
  for (const value of Object.values(byCategory)) value.volumeKg = round(value.volumeKg);

  const allExercises = summarizeExerciseHistory(history);
  const exercicios = [];
  for (const item of allExercises.values()) {
    const inPeriod = item.entries.filter((e) => inRange(e.date, range));
    if (inPeriod.length === 0) continue;
    const earlier = item.entries.filter((e) => e.date < range.start);
    const bestBefore = earlier.length ? Math.max(...earlier.map((e) => e.maxWeightKg)) : null;
    const bestE1rmBefore = earlier.length ? Math.max(...earlier.map((e) => e.bestE1rm)) : null;
    const maxWeight = Math.max(...inPeriod.map((e) => e.maxWeightKg));
    const bestE1rm = Math.max(...inPeriod.map((e) => e.bestE1rm));
    const last = earlier[earlier.length - 1];
    exercicios.push({
      nome: item.name,
      categoria: item.category,
      ...(item.cargaPorLado && { cargaPorLado: true }),
      ...(item.pesoCorporal && { pesoCorporal: true }),
      sessoes: inPeriod.length,
      series: inPeriod.reduce((sum, e) => sum + e.sets, 0),
      repeticoes: inPeriod.reduce((sum, e) => sum + e.reps, 0),
      volumeKg: round(inPeriod.reduce((sum, e) => sum + e.volume, 0)),
      cargaMaximaKg: maxWeight,
      melhor1rmEstimadoKg: round(bestE1rm),
      cargaMaximaAntesKg: bestBefore,
      ultimaCargaMaximaAntesKg: last ? last.maxWeightKg : null,
      novo: earlier.length === 0,
      recordeDeCarga: bestBefore !== null && maxWeight > bestBefore,
      recordeDe1rm: bestE1rmBefore !== null && bestE1rm > bestE1rmBefore,
    });
  }
  exercicios.sort((a, b) => b.volumeKg - a.volumeKg);
  const lastDay = new Date(range.end.getTime() - 1);
  const perfil = profileSummary(profile, lastDay);

  const aumentos = events
    .filter((e) => isRealIncrease(e) && inRange(e.occurredAt, range))
    .map((e) => ({
      exercicio: e.exerciseName || e.exerciseId,
      tipo: e.type,
      de: e.previousValue ?? null,
      para: e.newValue ?? null,
      data: dateKey(e.occurredAt),
    }));

  return {
    periodo: {
      inicio: dateKey(range.start),
      fim: dateKey(new Date(range.end.getTime() - DAY_MS)),
    },
    totais: totals,
    periodoAnterior: previousTotals && {
      periodo: {
        inicio: dateKey(previousRange.start),
        fim: dateKey(new Date(previousRange.end.getTime() - DAY_MS)),
      },
      totais: previousTotals,
      cardio: (({ sessoes, minutos, km }) => ({ sessoes, minutos, km }))(cardioSummary(previous, profile)),
      variacaoPercentual: {
        sessoes: percentChange(totals.sessoes, previousTotals.sessoes),
        volumeKg: percentChange(totals.volumeKg, previousTotals.volumeKg),
        series: percentChange(totals.series, previousTotals.series),
      },
    },
    treinos: current.map((s) => ({
      data: dateKey(s.date),
      ficha: s.workoutName,
      duracaoMin:
        s.startAt && s.endAt ? Math.round((s.endAt - s.startAt) / 60000) : null,
      ...periodTotals([s]),
      ...(cardioEntries(s).length && { cardio: cardioEntries(s).map(({ date, ...e }) => e) }),
      ordemDeTermino: finishOrder(s, history),
    })),
    cardio: cardioSummary(current, profile),
    ...(perfil && { perfil }),
    aquecimento: { feitos: warmupDone, pulados: warmupSkipped },
    percepcao: effort,
    naoRealizados: notDone,
    porCategoria: byCategory,
    exercicios: withBodyWeight(exercicios, perfil && perfil.pesoKg),
    aumentosRegistrados: aumentos,
    sessoesAntesDoPeriodo: before.length,
    ultimoTreinoAntes: before.length ? dateKey(before[before.length - 1].date) : null,
  };
}

/** Sessions before the Nova Era: kept only as the starting load of each exercise. */
function previousEra(sessions, since) {
  if (sessions.length === 0) return null;
  const pontoDePartida = [];
  for (const item of summarizeExerciseHistory(sessions).values()) {
    const last = item.entries[item.entries.length - 1];
    pontoDePartida.push({
      nome: item.name,
      categoria: item.category,
      ...(item.cargaPorLado && { cargaPorLado: true }),
      ...(item.pesoCorporal && { pesoCorporal: true }),
      sessoes: item.entries.length,
      ultimaData: dateKey(last.date),
      cargaKg: last.maxWeightKg,
      melhor1rmEstimadoKg: round(Math.max(...item.entries.map((e) => e.bestE1rm))),
    });
  }
  pontoDePartida.sort((a, b) => b.sessoes - a.sessoes);
  return {
    inicio: dateKey(sessions[0].date),
    fim: dateKey(sessions[sessions.length - 1].date),
    novaEraInicio: dateKey(since),
    totais: periodTotals(sessions),
    pontoDePartida,
  };
}

/**
 * Whole-history view: frequency, monthly series and long-term progression.
 * With `since` (start of the Nova Era) only later sessions count; earlier ones
 * become `eraAnterior` and each exercise gets its starting load.
 */
function computeOverallMetrics({ sessions, events = [], until, since = null, profile = null }) {
  const perfil = profileSummary(profile, new Date(until.getTime() - 1));
  const all = finishedSessions(sessions).filter((s) => s.date < until);
  const history = since ? all.filter((s) => s.date >= since) : all;
  const eraAnterior = since ? previousEra(all.filter((s) => s.date < since), since) : null;
  const startLoads = new Map(
    eraAnterior ? eraAnterior.pontoDePartida.map((e) => [exerciseKey({ exerciseName: e.nome }), e.cargaKg]) : [],
  );
  if (history.length === 0) {
    return {
      inicio: since ? dateKey(since) : null,
      totais: periodTotals([]),
      meses: [],
      exercicios: [],
      cardio: cardioSummary([]),
      ...(perfil && { perfil }),
      eraAnterior,
    };
  }
  const first = since || history[0].date;
  const weeks = Math.max(1, (until - startOfDay(first)) / (7 * DAY_MS));

  const months = new Map();
  for (const session of history) {
    const key = dateKey(session.date).slice(0, 7);
    if (!months.has(key)) months.set(key, []);
    months.get(key).push(session);
  }

  const exercicios = [];
  for (const item of summarizeExerciseHistory(history).values()) {
    const firstEntry = item.entries[0];
    const lastEntry = item.entries[item.entries.length - 1];
    exercicios.push({
      nome: item.name,
      categoria: item.category,
      ...(item.cargaPorLado && { cargaPorLado: true }),
      ...(item.pesoCorporal && { pesoCorporal: true }),
      sessoes: item.entries.length,
      primeiraData: dateKey(firstEntry.date),
      ultimaData: dateKey(lastEntry.date),
      cargaInicialKg: firstEntry.maxWeightKg,
      cargaAtualKg: lastEntry.maxWeightKg,
      cargaMaximaKg: Math.max(...item.entries.map((e) => e.maxWeightKg)),
      melhor1rmEstimadoKg: round(Math.max(...item.entries.map((e) => e.bestE1rm))),
      pontoDePartidaKg: startLoads.get(item.key) ?? null,
    });
  }
  exercicios.sort((a, b) => b.sessoes - a.sessoes);

  return {
    eraAnterior,
    inicio: dateKey(first),
    ultimoTreino: dateKey(history[history.length - 1].date),
    totais: periodTotals(history),
    mediaSessoesPorSemana: round(history.length / weeks, 2),
    meses: [...months.entries()].map(([mes, list]) => ({ mes, ...periodTotals(list) })),
    exercicios: perfil && perfil.pesoKg
      ? exercicios.map((e) => (e.pesoCorporal ? e : { ...e, cargaRelativaAtual: round(e.cargaAtualKg / perfil.pesoKg, 2) }))
      : exercicios,
    cardio: cardioSummary(history, profile),
    ...(perfil && { perfil }),
    aumentosRegistrados: events.filter(
      (e) => isRealIncrease(e) && e.occurredAt < until && (!since || e.occurredAt >= since),
    ).length,
  };
}

module.exports = {
  weekRange,
  previousMonthRange,
  isFirstSundayOfMonth,
  estimatedOneRepMax,
  computePeriodMetrics,
  computeOverallMetrics,
  dateKey,
};
