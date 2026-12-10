export type EmployeeFormValues = {
  employeeNo: string;
  firstName: string;
  lastName: string;
  gender: "M" | "F";
  birthDate: string | null;
  hireDate: string;
  separationDate: string | null;
  jobCode: string;
  departmentCode: string;
  effectiveDate: string;
  salary: number | null;
};

function isValidDate(value: string) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T00:00:00.000Z`);
  return !Number.isNaN(date.valueOf()) && date.toISOString().slice(0, 10) === value;
}

export function validateEmployeeForm(
  formData: FormData,
  limits = { employeeNo: 10, firstName: 50, lastName: 50 },
  allowEmptySalary = false,
) {
  const fields = [
    "employeeNo",
    "firstName",
    "lastName",
    "gender",
    "birthDate",
    "hireDate",
    "separationDate",
    "jobCode",
    "departmentCode",
    "effectiveDate",
    "salary",
  ] as const;
  const values = Object.fromEntries(
    fields.map((field) => [field, formData.get(field)]),
  ) as Record<(typeof fields)[number], FormDataEntryValue | null>;

  if (fields.some((field) => typeof values[field] !== "string")) {
    return { error: "Please fill in the employee form." } as const;
  }

  const employeeNo = (values.employeeNo as string).trim().toUpperCase();
  const firstName = (values.firstName as string).trim();
  const lastName = (values.lastName as string).trim();
  const gender = (values.gender as string).trim().toUpperCase();
  const birthDateValue = (values.birthDate as string).trim();
  const hireDate = (values.hireDate as string).trim();
  const separationDateValue = (values.separationDate as string).trim();
  const jobCode = (values.jobCode as string).trim().toUpperCase();
  const departmentCode = (values.departmentCode as string).trim().toUpperCase();
  const effectiveDate = (values.effectiveDate as string).trim();
  const salaryValue = (values.salary as string).trim();

  if (!employeeNo) return { error: "Employee number is required." } as const;
  if (!/^[A-Z0-9][A-Z0-9_-]*$/.test(employeeNo) || employeeNo.length > limits.employeeNo) {
    return { error: `Enter a valid employee number (up to ${limits.employeeNo} letters, numbers, hyphens, or underscores).` } as const;
  }
  if (!firstName) return { error: "First name is required." } as const;
  if (firstName.length > limits.firstName) return { error: `First name must be at most ${limits.firstName} characters.` } as const;
  if (!lastName) return { error: "Last name is required." } as const;
  if (lastName.length > limits.lastName) return { error: `Last name must be at most ${limits.lastName} characters.` } as const;
  if (gender !== "M" && gender !== "F") return { error: "Select a valid gender." } as const;

  const birthDate = birthDateValue || null;
  if (birthDate && !isValidDate(birthDate)) {
    return { error: "Enter a valid birth date." } as const;
  }
  if (!isValidDate(hireDate)) return { error: "Enter a valid hire date." } as const;
  if (birthDate && (birthDate > new Date().toISOString().slice(0, 10) || birthDate > hireDate)) {
    return { error: "Birth date must be on or before the hire date." } as const;
  }

  const separationDate = separationDateValue || null;
  if (separationDate && !isValidDate(separationDate)) {
    return { error: "Enter a valid separation date." } as const;
  }
  if (separationDate && separationDate < hireDate) {
    return { error: "Separation date cannot be earlier than the hire date." } as const;
  }
  if (!jobCode || jobCode.length > 10) {
    return { error: "Select a valid job." } as const;
  }
  if (!departmentCode || departmentCode.length > 10) {
    return { error: "Select a valid department." } as const;
  }
  if (!isValidDate(effectiveDate) || effectiveDate < hireDate) {
    return { error: "Assignment effective date must be a valid date on or after the hire date." } as const;
  }
  if (!salaryValue) {
    if (!allowEmptySalary) return { error: "Salary is required for a new employee assignment." } as const;
    return {
      values: {
        employeeNo,
        firstName,
        lastName,
        gender,
        birthDate,
        hireDate,
        separationDate,
        jobCode,
        departmentCode,
        effectiveDate,
        salary: null,
      } satisfies EmployeeFormValues,
    } as const;
  }
  if (!/^\d{1,8}(?:\.\d{1,2})?$/.test(salaryValue)) {
    return { error: "Enter a salary from 0 to 99,999,999.99 with at most two decimal places." } as const;
  }
  const salary = Number(salaryValue);
  if (!Number.isFinite(salary) || salary > 99999999.99) {
    return { error: "Enter a salary from 0 to 99,999,999.99." } as const;
  }

  return {
    values: {
      employeeNo,
      firstName,
      lastName,
      gender,
      birthDate,
      hireDate,
      separationDate,
      jobCode,
      departmentCode,
      effectiveDate,
      salary,
    } satisfies EmployeeFormValues,
  } as const;
}
