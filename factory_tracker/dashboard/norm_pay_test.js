// Tests for norm_pay.js. No Node needed: run with macOS's built-in
// JavaScriptCore from the dashboard folder:
//   /System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc norm_pay_test.js
// Prints "ok" lines and ends with "ALL PASSED", or stops at the first failure.
load('norm_pay.js');

let passed = 0;
function check(name, actual, expected) {
  const same = typeof expected === 'number' && typeof actual === 'number'
    ? Math.abs(actual - expected) < 1e-9
    : JSON.stringify(actual) === JSON.stringify(expected);
  if (!same) throw new Error(`${name}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
  passed++;
  print('ok  ' + name);
}

const items = [
  { id: 'i1', name: 'Item 1', average_per_day: 100 },
  { id: 'i2', name: 'Item 2', average_per_day: 40 },
  { id: 'nx', name: 'Fără normă', average_per_day: 0 },
];
const emp = (over) => ({ id: 'e1', name: 'Ana', company: 'X', active: true, base_salary: 4000, calcat: false, ...over });
const sub = (date, over) => ({
  employee_id: 'e1', work_date: date, excused_hours: 0, medical_leave: false,
  manual_percent: null, submission_lines: [], ...over,
});
const lines = (...pairs) => pairs.map(([item_id, quantity]) => ({ item_id, quantity }));

// June 2026: one working day unless stated; "today" is after the month.
function run({ workDays = ['2026-06-01'], employees = [emp()], submissions = [], today = '2026-12-31' }) {
  return NormPay.compute({ year: 2026, month: 6, today, workDays, employees, items, submissions });
}
const only = result => result.rows[0];

// The user's examples.
check('110 of a 100 norm = 110%',
  only(run({ submissions: [sub('2026-06-01', { submission_lines: lines(['i1', 110]) })] })).score, 1.1);
check('25% of item 1 + 70% of item 2 = 95%',
  only(run({ submissions: [sub('2026-06-01', { submission_lines: lines(['i1', 25], ['i2', 28]) })] })).score, 0.95);

// Excused hours, option B.
check('6 of 8 hours at 75% of the norm = 100%',
  only(run({ submissions: [sub('2026-06-01', { excused_hours: 2, submission_lines: lines(['i1', 75]) })] })).score, 1);
check('6 of 8 hours at half the norm = 66.7%',
  only(run({ submissions: [sub('2026-06-01', { excused_hours: 2, submission_lines: lines(['i1', 50]) })] })).score, 50 / 75);
const full = only(run({ workDays: ['2026-06-01', '2026-06-02'], submissions: [
  sub('2026-06-01', { excused_hours: 8 }),
  sub('2026-06-02', { submission_lines: lines(['i1', 50]) }),
] }));
check('8 excused hours = a 100% day', full.days[0].percent, 1);
check('8 excused hours counts as a day', full.score, 0.75);
check('excused hours are added up', full.excused, 8);

// CM leaves the day out.
const cm = only(run({ workDays: ['2026-06-01', '2026-06-02'], submissions: [
  sub('2026-06-01', { medical_leave: true }),
  sub('2026-06-02', { submission_lines: lines(['i1', 90]) }),
] }));
check('CM day is left out of the month', cm.score, 0.9);
check('CM days are counted', cm.cmDays, 1);
check('only the non-CM day is expected', cm.expectedDays, 1);
check('all-CM month has no score',
  only(run({ submissions: [sub('2026-06-01', { medical_leave: true })] })).score, null);

// No entry.
const absent = only(run({ workDays: ['2026-06-01', '2026-06-02'], submissions: [
  sub('2026-06-01', { submission_lines: lines(['i1', 100]) }),
] }));
check('working day with no entry = 0%', absent.score, 0.5);
check('absent days are counted', absent.absentDays, 1);
const calcatNoEntry = only(run({ employees: [emp({ calcat: true })] }));
check('Călcat with no entry = 100%', calcatNoEntry.score, 1);
check('Călcat no-entry days are counted', calcatNoEntry.noEntryDays, 1);
check('Călcat no-entry pays the full salary', calcatNoEntry.pay, 400000);

// Călcat entries.
check('Călcat entered at 90%',
  only(run({ employees: [emp({ calcat: true })], submissions: [sub('2026-06-01', { manual_percent: 90 })] })).score, 0.9);
check('Călcat %, excused hours only noted',
  only(run({ employees: [emp({ calcat: true })], submissions: [sub('2026-06-01', { manual_percent: 90, excused_hours: 4 })] })).score, 0.9);
check('ticked mid-month: a day entered with items keeps its item %',
  only(run({ employees: [emp({ calcat: true })], submissions: [sub('2026-06-01', { submission_lines: lines(['i1', 80]) })] })).score, 0.8);

// Bonus days (not marked as working).
const bonus = only(run({ submissions: [
  sub('2026-06-01', { submission_lines: lines(['i1', 100]) }),
  sub('2026-06-06', { submission_lines: lines(['i1', 100]) }),
] }));
check('Saturday at the norm adds a whole day', bonus.score, 2);
check('a bonus day is not expected', bonus.expectedDays, 1);
check('bonus with excused hours is not scaled up',
  only(run({ submissions: [
    sub('2026-06-01', { submission_lines: lines(['i1', 100]) }),
    sub('2026-06-06', { excused_hours: 4, submission_lines: lines(['i1', 50]) }),
  ] })).score, 1.5);
check('Călcat bonus of 120% adds 1.2 days',
  only(run({ employees: [emp({ calcat: true })], submissions: [sub('2026-06-06', { manual_percent: 120 })] })).score, 2.2);
check('CM on a bonus day changes nothing',
  only(run({ submissions: [
    sub('2026-06-01', { submission_lines: lines(['i1', 100]) }),
    sub('2026-06-06', { medical_leave: true }),
  ] })).score, 1);

// The design's worked example: 21 working days, 1 CM, 18 at norm, 1 day 6h at
// 75%, 1 with no entry, 1 Saturday at norm → 100%, 4000 RON.
{
  const wd = NormPay.daysOfMonth(2026, 6).filter(d => {
    const day = new Date(d + 'T00:00:00').getDay();
    return day !== 0 && day !== 6;
  }).slice(0, 21);
  const subs = [sub(wd[0], { medical_leave: true }), sub(wd[1], { excused_hours: 2, submission_lines: lines(['i1', 75]) })];
  for (const d of wd.slice(3)) subs.push(sub(d, { submission_lines: lines(['i1', 100]) }));
  subs.push(sub('2026-06-06', { submission_lines: lines(['i1', 100]) }));
  const r = only(run({ workDays: wd, submissions: subs }));
  check('worked example: score 100%', r.score, 1);
  check('worked example: pays 4000 RON', r.pay, 400000);
  check('worked example: 20 days expected', r.expectedDays, 20);
}

// Days not yet passed are left out.
const midMonth = only(run({ today: '2026-06-01', workDays: ['2026-06-01', '2026-06-02'], submissions: [
  sub('2026-06-01', { submission_lines: lines(['i1', 100]) }),
] }));
check('a future working day is not counted as absent', midMonth.score, 1);
check('a future day is marked as such', midMonth.days[1].type, NormPay.DAY_TYPES.FUTURE);

// Warnings.
const noNorm = run({ submissions: [sub('2026-06-01', { submission_lines: lines(['i1', 50], ['nx', 30]) })] });
check('item without a norm counts 0 points', only(noNorm).score, 0.5);
check('item without a norm is warned about', noNorm.warnings.itemsWithoutNorm, ['Fără normă']);
const noSalary = run({ employees: [emp({ base_salary: null })] });
check('employee without salary is warned about', noSalary.warnings.employeesWithoutSalary, ['Ana']);
check('employee without salary has no pay', only(noSalary).pay, null);
check('a salary of 0 is still a salary', run({ employees: [emp({ base_salary: 0 })] }).warnings.employeesWithoutSalary, []);
const noDays = run({ workDays: [], submissions: [sub('2026-06-06', { submission_lines: lines(['i1', 100]) })] });
check('month without working days is warned about', noDays.warnings.noWorkDays, true);
check('month without working days has no score', only(noDays).score, null);

// Who is listed.
const listed = run({ employees: [
  emp({ id: 'a', name: 'Activ' }),
  emp({ id: 'b', name: 'Inactiv cu zile', active: false }),
  emp({ id: 'c', name: 'Inactiv fără zile', active: false }),
], submissions: [sub('2026-06-01', { employee_id: 'b', submission_lines: lines(['i1', 100]) })] });
check('active employees and inactive ones with entries are listed',
  listed.rows.map(r => r.employee), ['Activ', 'Inactiv cu zile']);
check('entries from other months are ignored',
  only(run({ submissions: [sub('2026-07-01', { submission_lines: lines(['i1', 100]) })] })).score, 0);

print(`ALL PASSED (${passed})`);
