// Fills ranking/{uid}_{machineId} from every saved session of every person.
// Same rules as the app (lib/models/ranking.dart): loads are totals (per side
// x2), warmup/skipped/bodyweight/cardio do not count, 1RM is Epley and the
// relative load uses the body weight of the session day.
//
//   node ranking.js            -> shows what would be written (nothing saved)
//   node ranking.js --gravar   -> writes the entries (overwrites recomputed ones)

const { init, loadSessions, loadProfile, admin, fixText } = require('./firestore');

const epley = (load, reps) => (reps <= 1 ? load : load * (1 + reps / 30));

/** Last weighing up to the end of [date]'s day, else the first one. */
function bodyWeightOn(date, pesagens) {
  if (!pesagens.length) return null;
  const end = new Date(date.getFullYear(), date.getMonth(), date.getDate(), 23, 59, 59);
  let found = null;
  for (const p of pesagens) {
    if (p.date > end) break;
    found = p.pesoKg;
  }
  return found ?? pesagens[0].pesoKg;
}

const better = (a, b) => (!a ? b : !b ? a : b.valor > a.valor ? b : a);

/**
 * Best marks per machine id: { [machineId]: { carga, rm1, relativa } } with
 * marks { valor, cargaKg, reps, em }. [idByName] resolves old sessions
 * without exerciseId; [pesagens] are sorted by date.
 */
function rankingMarks(sessions, pesagens, idByName) {
  const byMachine = {};
  for (const session of sessions) {
    if (!session.date || session.status === 'inProgress' || session.status === 'abandoned') continue;
    const bodyWeight = bodyWeightOn(session.date, pesagens);
    for (const e of session.exercises) {
      if (e.isWarmup || e.status === 'skipped' || e.pesoCorporal || e.cardio) continue;
      const id = e.exerciseId || idByName.get(e.exerciseName.trim().toLowerCase());
      if (!id) continue;
      for (const s of e.sets) {
        if (!(s.reps > 0) || !(s.weightKg > 0)) continue;
        const mark = (valor) => ({ valor, cargaKg: s.weightKg, reps: s.reps, em: session.date });
        const current = byMachine[id] || {};
        current.carga = better(current.carga, mark(s.weightKg));
        current.rm1 = better(current.rm1, mark(epley(s.weightKg, s.reps)));
        if (bodyWeight > 0) current.relativa = better(current.relativa, mark(s.weightKg / bodyWeight));
        byMachine[id] = current;
      }
    }
  }
  return byMachine;
}

async function main() {
  const write = process.argv.includes('--gravar');
  const { db } = init();
  const [history, catalog] = await Promise.all([
    db.collection('workout_history').select('ownerUid').get(),
    db.collection('machine_catalog').get(),
  ]);
  const idByName = new Map(
    catalog.docs.map((doc) => [fixText(doc.get('nome_popular')).trim().toLowerCase(), doc.id]),
  );
  const nameById = new Map(catalog.docs.map((doc) => [doc.id, fixText(doc.get('nome_popular'))]));
  const uids = [...new Set(history.docs.map((doc) => doc.get('ownerUid')).filter(Boolean))];

  let total = 0;
  for (const uid of uids) {
    const [sessions, profile, user] = await Promise.all([
      loadSessions(db, uid),
      loadProfile(db, uid),
      db.collection('users').doc(uid).get(),
    ]);
    const displayName =
      fixText(user.get('displayName')).trim() || String(user.get('email') || '').split('@')[0] || 'Atleta';
    const marks = rankingMarks(sessions, profile?.pesagens || [], idByName);
    const ids = Object.keys(marks);
    total += ids.length;
    console.log(`\n${displayName} (${uid}): ${ids.length} máquina(s), ${sessions.length} sessão(ões)`);
    for (const id of ids) {
      const m = marks[id];
      const fmt = (x) => (x ? `${x.valor.toFixed(x === m.relativa ? 2 : 1)}` : '-');
      console.log(`  ${(nameById.get(id) || id).padEnd(34)} carga ${fmt(m.carga)}  1RM ${fmt(m.rm1)}  rel ${fmt(m.relativa)}`);
    }
    if (!write) continue;
    const batch = db.batch();
    for (const id of ids) {
      const stamp = (mark) => mark && { ...mark, em: admin.firestore.Timestamp.fromDate(mark.em) };
      batch.set(db.collection('ranking').doc(`${uid}_${id}`), {
        uid,
        displayName,
        machineId: id,
        ...(marks[id].carga && { carga: stamp(marks[id].carga) }),
        ...(marks[id].rm1 && { rm1: stamp(marks[id].rm1) }),
        ...(marks[id].relativa && { relativa: stamp(marks[id].relativa) }),
        atualizadoEm: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }
  console.log(`\n${total} entrada(s) ${write ? 'gravadas' : 'calculadas (nada gravado; use --gravar)'}.`);
}

if (require.main === module) {
  main().catch((error) => {
    console.error(error.message);
    process.exit(1);
  });
}

module.exports = { rankingMarks, bodyWeightOn, epley };
