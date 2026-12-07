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
