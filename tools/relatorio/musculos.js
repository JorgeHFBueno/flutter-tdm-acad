// Sets musculo_principal / musculos_secundarios on machine_catalog, used by
// the body drawing on Início. Keys match Muscle in lib/models/muscle.dart;
// "nenhum" = no body region (cardio). Machines not listed keep the default
// from their category (pernas -> quadriceps).
//
//   node musculos.js            -> shows the table (nothing saved)
//   node musculos.js --gravar   -> writes the two fields

const { init, fixText } = require('./firestore');

// id: [principal, [secundarios]]
const MAPA = {
  // Peito
  supino_simples: ['peito', ['triceps', 'ombros']],
  supino_reto_maquina: ['peito', ['triceps', 'ombros']],
  supino_inclinado_halteres: ['peito', ['ombros', 'triceps']],
  peitoral_robo: ['peito', ['triceps', 'ombros']],
  voador: ['peito', []],
  Q2xD6w5WqElClTNwW3dK: ['peito', ['ombros']], // Cross Peito Baixa
  l0XZC9Odrm2lmtFJAibq: ['peito', ['ombros']], // Cross Alto
  // Costas
  puxada_alta_barra: ['costas', ['biceps']],
  puxada_frente: ['costas', ['biceps']],
  dorsal_maquina: ['costas', ['biceps']],
  remada_baixa: ['costas', ['biceps', 'trapezio']],
  remada_baixa_unilateral: ['costas', ['biceps']],
  TJO881rJNQH8s1scP7dd: ['costas', ['biceps', 'trapezio']], // Remada Baixa Curvada
  STe6wrsZ5puZK6bRvsYj: ['costas', ['triceps']], // Pull Down
  Q7PDyyAeR0X2h07mxUCl: ['costas', ['biceps']], // Barra Supino (remada invertida)
  '6x3UZn8uBvN31YGAUQtU': ['costas', ['biceps']], // Serrote
  QT2f0SN3dYAOVEu09LOK: ['costas', ['biceps']], // Serrote (aposentado)
  ALUDmy0CBaLjYO8wfy7c: ['costas', ['ombros', 'trapezio']], // Crucifixo Inverso
  encolhimento: ['trapezio', []],
  antebraco_barra: ['antebraco', []],
  // Ombros
  desenvolvimento_ombro: ['ombros', ['triceps']],
  ombro_maquina: ['ombros', ['triceps']],
  elevacao_lateral_halteres: ['ombros', ['trapezio']],
  // Braços
  barra_w: ['biceps', ['antebraco']],
  biceps_cadeira: ['biceps', ['antebraco']],
  biceps_halters: ['biceps', ['antebraco']],
  caw0VYC8tInonEZW3woM: ['biceps', ['antebraco']], // Biceps Corda
  J7wI68pHFno4ZZOdVxuO: ['biceps', ['antebraco']], // Rosca inclinada
  triceps_barra: ['triceps', []],
  triceps_corda: ['triceps', []],
  FgSiac7RCh0bjlQZWUlc: ['triceps', []], // Tríceps corda costas
  // Pernas
  leg_45: ['quadriceps', ['gluteos', 'posterior']],
  leg_press_45: ['quadriceps', ['gluteos', 'posterior']],
  extensora: ['quadriceps', []],
  agachamento: ['quadriceps', ['gluteos', 'posterior']],
  mesa_flexora: ['posterior', ['panturrilhas']],
  TcGtaCDJBcngBYjrv0nE: ['posterior', ['gluteos']], // Stiff
  adutor_fecha: ['adutores', []],
  '2dXDsi9kFnWE3SuPbOsD': ['adutores', []], // adutor (aposentado)
  abdutor_abre: ['gluteos', []],
  JbaqTNu1VnTVKjec5Mya: ['gluteos', ['posterior']], // Elevação pélvica no Smith
  panturrilha_cadeira: ['panturrilhas', []],
  aquecimento_esteira_1km: ['nenhum', []],
  // Abdômen
  abdominal_inclinado: ['core', []],
  abs_invertido: ['core', []],
  abs_perna: ['core', []],
  FRCIZvQQdArSM70AW4La: ['core', []], // Elevação de pernas deitado
  QtUzzzWiCmpAvHwN3tpu: ['core', []], // Abs Banco
  // Cardio
  cardio_a_pe: ['nenhum', []],
  cardio_a_pe_esteira: ['nenhum', []],
  cardio_bicicleta: ['nenhum', []],
  cardio_bicicleta_maquina: ['nenhum', []],
};

const MUSCULOS = new Set([
  'ombros', 'peito', 'biceps', 'antebraco', 'core', 'quadriceps', 'adutores',
  'trapezio', 'costas', 'triceps', 'gluteos', 'posterior', 'panturrilhas', 'nenhum',
]);

function validate(mapa) {
  for (const [id, [principal, secundarios]] of Object.entries(mapa)) {
    for (const key of [principal, ...secundarios]) {
      if (!MUSCULOS.has(key)) throw new Error(`${id}: músculo desconhecido "${key}"`);
    }
    if (secundarios.includes(principal)) throw new Error(`${id}: principal repetido nos secundários`);
  }
}

async function main() {
  validate(MAPA);
  const write = process.argv.includes('--gravar');
  const { db } = init();
  const catalog = await db.collection('machine_catalog').get();
  const byId = new Map(catalog.docs.map((doc) => [doc.id, doc]));
  for (const id of Object.keys(MAPA)) {
    if (!byId.has(id)) console.log(`(não existe no catálogo: ${id})`);
  }
  const batch = db.batch();
  let count = 0;
  for (const doc of catalog.docs.sort((a, b) => String(a.get('categoria')).localeCompare(b.get('categoria')))) {
    const entry = MAPA[doc.id];
    const name = fixText(doc.get('nome_popular'));
    if (!entry) {
      console.log(`  ${name.padEnd(34)} (sem mapa: usa a categoria ${doc.get('categoria')})`);
      continue;
    }
    const [principal, secundarios] = entry;
    console.log(`  ${name.padEnd(34)} ${principal.padEnd(12)} ${secundarios.join(', ')}`);
    batch.update(doc.ref, { musculo_principal: principal, musculos_secundarios: secundarios });
    count += 1;
  }
  if (write) await batch.commit();
  console.log(`\n${count} máquina(s) ${write ? 'gravadas' : 'classificadas (nada gravado; use --gravar)'}.`);
}

if (require.main === module) {
  main().catch((error) => {
    console.error(error.message);
    process.exit(1);
  });
}

module.exports = { MAPA, validate };
