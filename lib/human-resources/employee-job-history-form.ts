export type EmployeeJobHistoryValues = {
  effectiveDate: string;
  jobCode: string;
  departmentCode: string;
  salary: number;
};

function isValidDate(value: string) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T00:00:00.000Z`);
  return !Number.isNaN(date.valueOf()) && date.toISOString().slice(0, 10) === value;
}

export function validateEmployeeJobHistoryForm(formData: FormData) {
  const effectiveDateValue = formData.get("effectiveDate");
  const jobCodeValue = formData.get("jobCode");
  const departmentCodeValue = formData.get("departmentCode");
  const salaryValue = formData.get("salary");
  if (
    typeof effectiveDateValue !== "string"
    || typeof jobCodeValue !== "string"
    || typeof departmentCodeValue !== "string"
    || typeof salaryValue !== "string"
  ) {
    return { error: "Please fill in the Job History form." } as const;
  }

  const effectiveDate = effectiveDateValue.trim();
  const jobCode = jobCodeValue.trim().toUpperCase();
  const departmentCode = departmentCodeValue.trim().toUpperCase();
  const salaryText = salaryValue.trim();
  if (!isValidDate(effectiveDate)) return { error: "Enter a valid effective date." } as const;
  if (!/^[A-Z0-9][A-Z0-9_-]{0,9}$/.test(jobCode)) return { error: "Select a valid job." } as const;
  if (!/^[A-Z0-9][A-Z0-9_-]{0,9}$/.test(departmentCode)) {
    return { error: "Select a valid department." } as const;
  }
  if (!/^\d{1,8}(?:\.\d{1,2})?$/.test(salaryText)) {
    return { error: "Enter a salary from 0 to 99,999,999.99 with at most two decimal places." } as const;
  }
  const salary = Number(salaryText);
  if (!Number.isFinite(salary) || salary > 99999999.99) {
    return { error: "Enter a salary from 0 to 99,999,999.99." } as const;
  }

  return {
    values: {
      effectiveDate,
      jobCode,
      departmentCode,
      salary,
    } satisfies EmployeeJobHistoryValues,
  } as const;
}
