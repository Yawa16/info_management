"use client";

import { useId, useRef, useState } from "react";
import ProductPriceDeleteButton from "@/components/ProductPriceDeleteButton";
import ProductPriceEditForm from "@/components/ProductPriceEditForm";
import ProductPriceForm from "@/components/ProductPriceForm";
import {
  getProductPricesByStatus,
  type CurrentProductPrice,
  type ProductPrice,
  type ProductPriceStatusFilter,
} from "@/lib/products/list";
import { formatProductCode, formatProductPrice } from "@/lib/products/format";

export default function ProductPricesMenu({
  productCode,
  description,
  unit,
  prices,
  currentPrice,
  canAddPrice,
  canEditPrice,
  canDeletePrice,
}: {
  productCode: string;
  description: string | null;
  unit: string | null;
  prices: ProductPrice[];
  currentPrice: CurrentProductPrice | undefined;
  canAddPrice: boolean;
  canEditPrice: boolean;
  canDeletePrice: boolean;
}) {
  const dialog = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  const [statusFilter, setStatusFilter] = useState<ProductPriceStatusFilter>("Active");
  const visiblePrices = getProductPricesByStatus(prices, statusFilter);

  return (
    <>
      <button
        aria-label={`Manage prices for ${formatProductCode(productCode)}`}
        className="customer-edit"
        onClick={() => dialog.current?.showModal()}
        type="button"
      >
        Prices
      </button>
      <dialog aria-labelledby={titleId} className="customer-dialog product-prices-dialog" ref={dialog}>
        <div className="customer-form">
          <header className="customer-dialog-header">
            <h2 id={titleId}>Price History — {formatProductCode(productCode)}</h2>
            <button aria-label="Close" onClick={() => dialog.current?.close()} type="button">×</button>
          </header>
          <p className="product-prices-subtitle">
            {description || "Product"} · Unit: {unit || "—"}
          </p>
          <section aria-label={`${formatProductCode(productCode)} price history`}>
            <header className="product-prices-heading">
              <nav className="product-price-tabs" aria-label="Filter prices by status">
                {(["Active", "Inactive", "All"] as const).map((status) => (
                  <button
                    key={status}
                    aria-pressed={statusFilter === status}
                    className={statusFilter === status ? "is-current" : undefined}
                    onClick={() => setStatusFilter(status)}
                    type="button"
                  >
                    {status}
                  </button>
                ))}
              </nav>
              {canAddPrice && (
                <ProductPriceForm productCode={productCode} description={description} />
              )}
            </header>
            <div className="product-price-history-scroll">
              <table className="user-management-table product-price-history-table">
                <thead>
                  <tr>
                    <th scope="col">Effective Date</th>
                    <th scope="col">Unit Price</th>
                    <th scope="col">Status</th>
                    <th scope="col">Stamp</th>
                    <th scope="col">Actions</th>
                  </tr>
                </thead>
                <tbody>
                  {visiblePrices.length > 0 ? visiblePrices.map((price) => {
                    const isCurrent = currentPrice?.effectiveDate === price.effectiveDate;
                    return (
                      <tr key={price.effectiveDate}>
                        <td data-label="Effective Date">{price.effectiveDate}</td>
                        <td data-label="Unit Price" className={isCurrent ? "product-price-current" : undefined}>
                          {formatProductPrice(price.unitPrice)}
                        </td>
                        <td data-label="Status">
                          <span className={`user-status-badge ${price.status === "Active" ? "status-active" : "customer-status-inactive"}`}>
                            {price.status}
                          </span>
                        </td>
                        <td data-label="Stamp" className="product-price-stamp">{price.stamp}</td>
                        <td data-label="Actions" className="product-price-actions">
                          {price.status === "Active" && canEditPrice && (
                            <ProductPriceEditForm
                              productCode={productCode}
                              description={description}
                              price={price}
                            />
                          )}
                          {price.status === "Active" && canDeletePrice && (
                            <ProductPriceDeleteButton
                              productCode={productCode}
                              description={description}
                              price={price}
                            />
                          )}
                          {price.status === "Inactive" && "—"}
                          {price.status === "Active" && !canEditPrice && !canDeletePrice && "—"}
                        </td>
                      </tr>
                    );
                  }) : (
                    <tr>
                      <td colSpan={5} className="product-prices-empty">
                        No {statusFilter.toLowerCase()} prices found.
                      </td>
                    </tr>
                  )}
                </tbody>
              </table>
            </div>
          </section>
        </div>
      </dialog>
    </>
  );
}
