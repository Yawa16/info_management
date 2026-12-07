export type JobFormValues = {
  code: string;
  description: string;
};

const JOB_CODE_PATTERN = /^[A-Z0-9][A-Z0-9_-]{0,9}$/;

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
    return { error: "Enter a valid job code (up to 10 letters, numbers, hyphens, or underscores)." } as const;
  }
  if (!values.description) return { error: "Job description is required." } as const;
  if (values.description.length > 50) {
    return { error: "Job description must be at most 50 characters." } as const;
  }
  return { values } as const;
}
