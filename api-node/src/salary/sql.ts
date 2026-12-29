import { photoNameSql } from '../common/sql.ts'

// One row per employee. $1 and $2 are the first and last day of the month; earlier days form "carried".
export const salarySql = `
  select e.id as "employeeId", e.name, e.active, ${photoNameSql('e')} as photo,
    (e.opening_balance + a.before - p.before)::float8 as carried,
    a.hours::float8 as hours, a.overtime::float8 as overtime, a.earned::float8 as earned,
    p.advance::float8 as advance, p.expense::float8 as expense, p.salary::float8 as paid,
    (e.opening_balance + a.before - p.before + a.earned - p.advance - p.expense - p.salary)::float8 as due
  from employees e
  cross join lateral (
    select coalesce(sum(earned) filter (where work_date < $1), 0) as before,
      coalesce(sum(earned) filter (where work_date >= $1), 0) as earned,
      coalesce(sum(hours) filter (where work_date >= $1), 0) as hours,
      coalesce(sum(greatest(hours - 8, 0)) filter (where work_date >= $1), 0) as overtime
    from attendance where employee_id = e.id and work_date <= $2
  ) a
  cross join lateral (
    select coalesce(sum(amount) filter (where applies_on < $1), 0) as before,
      coalesce(sum(amount) filter (where applies_on >= $1 and kind = 'advance'), 0) as advance,
      coalesce(sum(amount) filter (where applies_on >= $1 and kind = 'expense'), 0) as expense,
      coalesce(sum(amount) filter (where applies_on >= $1 and kind = 'salary'), 0) as salary
    from employee_payments where employee_id = e.id and applies_on <= $2 and voided_at is null
  ) p`
