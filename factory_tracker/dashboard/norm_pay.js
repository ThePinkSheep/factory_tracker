// Pay by norm (trial). Pure calculation, no page or database access, so it
// can be tested on its own (dashboard/norm_pay_test.js).
//
// Rules (agreed 2026-12):
//   Norm of an item  = pieces in a full 8-hour day (items.average_per_day).
//   Points of a day  = Σ pieces ÷ norm.
//
//   On a working day (marked in the app's calendar):
//     CM                      → the day is left out of the month
//     manual % (Călcat)       → that %, final (excused hours only noted)
//     8 excused hours         → 100%
//     items / excused hours   → points ÷ (1 − excused hours ÷ 8)
//     no entry                → 0%, or 100% for a Călcat employee
//                               (days after today are left out until they pass)
//   On any other day an entry is a bonus: its points, or its manual %, with
//   no scaling for excused hours. CM there changes nothing.
//
//   Month: score = (Σ day % + Σ bonus) ÷ (working days − CM days)
//          pay   = base salary × score
(function (root) {
  'use strict';

  const DAY_TYPES = {
    WORK: 'Lucru',
    MANUAL: 'Manual',
    CM: 'CM',
    EXCUSED_FULL: 'Învoit 8h',
    ABSENT: 'Absent',
    NO_ENTRY_100: '100% (fără înregistrare)',
    BONUS: 'Bonus',
    FUTURE: 'Încă nu a trecut',
  };

  const pad2 = n => String(n).padStart(2, '0');

  // Every date of the month as YYYY-MM-DD; month is 1-12.
  function daysOfMonth(year, month) {
    const last = new Date(year, month, 0).getDate();
    const out = [];
    for (let d = 1; d <= last; d++) out.push(`${year}-${pad2(month)}-${pad2(d)}`);
    return out;
  }

  function normOf(item) {
    const n = Number(item?.average_per_day);
    return Number.isFinite(n) && n > 0 ? n : null;
  }

  // Points of one entry's lines; names of items without a norm go to missing.
  function pointsOf(sub, itemsById, missing) {
    let points = 0;
    const pieces = [];
    for (const line of sub.submission_lines || []) {
      const item = itemsById.get(line.item_id);
      const name = item?.name || '-';
      const norm = normOf(item);
      if (norm === null) missing.add(name);
      else points += line.quantity / norm;
      pieces.push({ item: name, quantity: line.quantity, norm });
    }
    return { points, pieces };
  }

  /**
   * @param {object} input
   *   year, month (1-12), today ('YYYY-MM-DD'),
   *   workDays:    ['YYYY-MM-DD', ...] marked as working days
   *   employees:   [{id, name, company, active, base_salary, calcat}]
   *   items:       [{id, name, average_per_day}]
   *   submissions: [{employee_id, work_date, excused_hours, medical_leave,
   *                  manual_percent, submission_lines: [{item_id, quantity}]}]
   * @returns {{rows, warnings, monthWorkDays}}
   *   percent and score are fractions (1 = 100%); pay is in bani.
   */
  function compute(input) {
    const { year, month, today } = input;
    const monthDays = daysOfMonth(year, month);
    const inMonth = new Set(monthDays);
    const workDays = new Set((input.workDays || []).filter(d => inMonth.has(d)));
    const itemsById = new Map((input.items || []).map(i => [i.id, i]));

    const subsByEmp = new Map();
    for (const s of input.submissions || []) {
      if (!inMonth.has(s.work_date)) continue;
      if (!subsByEmp.has(s.employee_id)) subsByEmp.set(s.employee_id, new Map());
      subsByEmp.get(s.employee_id).set(s.work_date, s);
    }

    // Active employees, plus inactive ones who have entries this month.
    const employees = (input.employees || [])
      .filter(e => e.active !== false || subsByEmp.has(e.id))
      .sort((a, b) => String(a.name).localeCompare(String(b.name), 'ro'));

    const missingNorm = new Set();
    const noSalary = [];

    const rows = employees.map(emp => {
      const subs = subsByEmp.get(emp.id) || new Map();
      const salary = emp.base_salary === null || emp.base_salary === undefined || emp.base_salary === ''
        ? null : Number(emp.base_salary);
      if (salary === null) noSalary.push(emp.name);

      let sum = 0, expected = 0, cmDays = 0, absentDays = 0, noEntryDays = 0, excused = 0;
      const days = [];

      for (const date of monthDays) {
        const sub = subs.get(date);
        const working = workDays.has(date);
        if (sub) excused += sub.excused_hours || 0;
        if (!working && !sub) continue;

        const day = { date, type: null, percent: null, counted: false, excused: sub?.excused_hours || 0, pieces: [] };

        if (!working) {
          // Bonus day: not expected, whatever is done is added.
          if (sub.medical_leave) {
            day.type = DAY_TYPES.CM;
          } else if (sub.manual_percent !== null && sub.manual_percent !== undefined) {
            day.type = DAY_TYPES.BONUS;
            day.percent = sub.manual_percent / 100;
          } else {
            const { points, pieces } = pointsOf(sub, itemsById, missingNorm);
            day.type = DAY_TYPES.BONUS;
            day.percent = points;
            day.pieces = pieces;
          }
          if (day.percent !== null) { sum += day.percent; day.counted = true; }
          days.push(day);
          continue;
        }

        if (!sub) {
          if (today && date > today) {
            day.type = DAY_TYPES.FUTURE;
          } else if (emp.calcat) {
            day.type = DAY_TYPES.NO_ENTRY_100;
            day.percent = 1;
            noEntryDays++;
          } else {
            day.type = DAY_TYPES.ABSENT;
            day.percent = 0;
            absentDays++;
          }
        } else if (sub.medical_leave) {
          day.type = DAY_TYPES.CM;
          cmDays++;
        } else if (sub.manual_percent !== null && sub.manual_percent !== undefined) {
          day.type = DAY_TYPES.MANUAL;
          day.percent = sub.manual_percent / 100;
        } else {
          const { points, pieces } = pointsOf(sub, itemsById, missingNorm);
          day.pieces = pieces;
          const hours = Math.min(Math.max(sub.excused_hours || 0, 0), 8);
          if (hours >= 8) {
            day.type = DAY_TYPES.EXCUSED_FULL;
            day.percent = 1;
          } else {
            day.type = DAY_TYPES.WORK;
            day.percent = points / (1 - hours / 8);
          }
        }

        if (day.percent !== null) {
          sum += day.percent;
          expected++;
          day.counted = true;
        }
        days.push(day);
      }

      const score = workDays.size && expected > 0 ? sum / expected : null;
      const pay = score !== null && salary !== null ? Math.round(salary * 100 * score) : null;

      return {
        employeeId: emp.id,
        employee: emp.name,
        company: emp.company || '',
        calcat: !!emp.calcat,
        workDays: workDays.size,
        expectedDays: expected,
        cmDays,
        absentDays,
        noEntryDays,
        excused,
        score,
        baseSalary: salary,
        pay,
        days,
      };
    });

    return {
      rows,
      monthWorkDays: workDays.size,
      warnings: {
        noWorkDays: workDays.size === 0,
        itemsWithoutNorm: [...missingNorm].sort((a, b) => a.localeCompare(b, 'ro')),
        employeesWithoutSalary: noSalary,
      },
    };
  }

  root.NormPay = { compute, daysOfMonth, DAY_TYPES };
})(typeof window !== 'undefined' ? window : globalThis);
