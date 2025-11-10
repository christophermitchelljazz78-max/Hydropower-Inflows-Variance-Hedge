;; basin-inflows-oracle
;; On-chain registry to publish seasonal hydrologic signals (snowpack SWE, precipitation, runoff forecasts)
;; indexed by period. A trusted admin can upsert data; anyone can read.

;; -----------------------------------------------------------------------------
;; Constants
;; -----------------------------------------------------------------------------

(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-PERIOD-NOT-FOUND (err u101))
(define-constant ERR-INVALID-VALUE (err u102))

(define-constant CONTRACT-OWNER tx-sender)

;; -----------------------------------------------------------------------------
;; Data maps and vars
;; -----------------------------------------------------------------------------

;; Admin principal authorized to upsert inflow data
(define-data-var admin principal CONTRACT-OWNER)

;; Map: period-id -> inflow tuple
;; period-id: uint chosen by publisher (e.g. 202501 for Jan-2025)
;; swe: snow-water-equivalent in mm or cm (scaled)
;; precip: precipitation in mm (scaled)
;; runoff: forecasted runoff in cubic meters (scaled)
(define-map inflow-data
  { period-id: uint }
  {
    swe: uint,
    precip: uint,
    runoff: uint,
    updated-at: uint
  }
)

;; List of all period-ids that have been recorded
(define-data-var period-ids (list 100 uint) (list))

;; -----------------------------------------------------------------------------
;; Private functions
;; -----------------------------------------------------------------------------

(define-private (is-admin (caller principal))
  (is-eq caller (var-get admin))
)

;; Helper to check if a period exists in the list
(define-private (period-exists (target uint) (item uint))
  (or (is-eq target item) (is-eq target item))
)

;; Add period to list if not already present
(define-private (add-period-id (period uint))
  (let ((current-list (var-get period-ids)))
    (if (is-none (index-of? current-list period))
      (var-set period-ids (unwrap-panic (as-max-len? (append current-list period) u100)))
      true
    )
  )
)

;; -----------------------------------------------------------------------------
;; Read-only functions
;; -----------------------------------------------------------------------------

;; Get inflow data for a given period
(define-read-only (get-inflow (period-id uint))
  (ok (map-get? inflow-data { period-id: period-id }))
)

;; Get current admin
(define-read-only (get-admin)
  (ok (var-get admin))
)

;; Get all recorded period IDs
(define-read-only (get-all-periods)
  (ok (var-get period-ids))
)

;; Get multiple inflows at once
(define-read-only (get-inflows-batch (periods (list 20 uint)))
  (ok (map get-inflow-item periods))
)

(define-private (get-inflow-item (period uint))
  (map-get? inflow-data { period-id: period })
)

;; Check if period exists
(define-read-only (has-period (period-id uint))
  (ok (is-some (map-get? inflow-data { period-id: period-id })))
)

;; Get total number of periods recorded
(define-read-only (get-period-count)
  (ok (len (var-get period-ids)))
)

;; -----------------------------------------------------------------------------
;; Admin functions
;; -----------------------------------------------------------------------------

;; Set a new admin (only current admin or contract owner)
(define-public (set-admin (new-admin principal))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (var-set admin new-admin)
    (ok true)
  )
)

;; Upsert inflow data for a period
(define-public (upsert-inflow (period-id uint) (swe uint) (precip uint) (runoff uint))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> period-id u0) ERR-INVALID-VALUE)
    (asserts! (> swe u0) ERR-INVALID-VALUE)
    (asserts! (> precip u0) ERR-INVALID-VALUE)
    (asserts! (> runoff u0) ERR-INVALID-VALUE)
    
    (map-set inflow-data
      { period-id: period-id }
      {
        swe: swe,
        precip: precip,
        runoff: runoff,
        updated-at: stacks-block-height
      }
    )
    (add-period-id period-id)
    (ok true)
  )
)

;; Batch upsert for multiple periods
(define-public (upsert-inflows-batch 
    (periods (list 10 uint))
    (swes (list 10 uint))
    (precips (list 10 uint))
    (runoffs (list 10 uint))
  )
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (len periods) (len swes)) ERR-INVALID-VALUE)
    (asserts! (is-eq (len periods) (len precips)) ERR-INVALID-VALUE)
    (asserts! (is-eq (len periods) (len runoffs)) ERR-INVALID-VALUE)
    
    (ok (map upsert-inflow-item 
      periods swes precips runoffs))
  )
)

(define-private (upsert-inflow-item (period uint) (swe uint) (precip uint) (runoff uint))
  (begin
    (map-set inflow-data
      { period-id: period }
      {
        swe: swe,
        precip: precip,
        runoff: runoff,
        updated-at: stacks-block-height
      }
    )
    (add-period-id period)
    true
  )
)

;; Delete inflow data for a period (admin only)
(define-public (delete-inflow (period-id uint))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? inflow-data { period-id: period-id })) ERR-PERIOD-NOT-FOUND)
    (map-delete inflow-data { period-id: period-id })
    (ok true)
  )
)

