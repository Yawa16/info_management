export type JobFormValues = {
  code: string;
  description: string;
};

const JOB_CODE_PATTERN = /^[A-Z0-9][A-Z0-9_-]{0,3}$/;

export function validateJobForm(formData: FormData) {
  const code = formData.get("code");
  const description = formData.get("description");
  if (typeof code !== "string" || typeof description !== "string") {
    return { error: "Please fill in the job form." } as const;
  }

  const values = {
    code: code.trim().toUpperCase(),
    description: description.trim(),
  };
  if (!values.code) return { error: "Job code is required." } as const;
  if (!JOB_CODE_PATTERN.test(values.code)) {
    return { error: "Enter a valid job code (up to 4 letters, numbers, hyphens, or underscores)." } as const;
  }
  if (!values.description) return { error: "Job description is required." } as const;
  if (values.description.length > 20) {
    return { error: "Job description must be at most 20 characters." } as const;
  }
  return { values } as const;
}

export type DepartmentFormValues = {
  code: string;
  name: string;
};

export function validateDepartmentForm(formData: FormData) {
  const code = formData.get("code");
  const name = formData.get("name");
  if (typeof code !== "string" || typeof name !== "string") {
    return { error: "Please fill in the department form." } as const;
  }

  const values = {
    code: code.trim().toUpperCase(),
    name: name.trim(),
  };
  if (!values.code) return { error: "Department code is required." } as const;
  if (values.code.length > 3 || !/^[A-Z0-9]+$/.test(values.code)) {
    return { error: "Enter a valid department code (up to 3 letters or numbers)." } as const;
  }
  if (!values.name) return { error: "Department name is required." } as const;
  if (values.name.length > 20) {
    return { error: "Department name must be at most 20 characters." } as const;
  }
  return { values } as const;
}
