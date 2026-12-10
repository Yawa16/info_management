"use client";

export default function ReportPrintButton() {
  return (
    <button className="report-print-button" onClick={() => window.print()} type="button">
      Print / Save as PDF
    </button>
  );
}
