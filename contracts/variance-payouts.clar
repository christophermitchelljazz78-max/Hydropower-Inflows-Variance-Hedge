;; variance-payouts
;; Parametric hedge contract that pays when realized variance of inflows deviates beyond configured bands.
;; Position owners fund hedges, record realized variance, and claim payouts when bands are breached.

;; -----------------------------------------------------------------------------
;; Constants
;; -----------------------------------------------------------------------------

(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-HEDGE-NOT-FOUND (err u301))
(define-constant ERR-HEDGE-EXISTS (err u302))
(define-constant ERR-INVALID-PARAMETERS (err u303))
(define-constant ERR-INSUFFICIENT-BALANCE (err u304))
(define-constant ERR-VARIANCE-NOT-SET (err u305))
(define-constant ERR-ALREADY-CLAIMED (err u306))
(define-constant ERR-NO-PAYOUT-DUE (err u307))
(define-constant ERR-TRANSFER-FAILED (err u308))

;; -----------------------------------------------------------------------------
;; Data maps and vars
;; -----------------------------------------------------------------------------

;; Hedge position data
;; - owner: principal who created and manages the hedge
;; - band-lower: lower variance threshold
;; - band-upper: upper variance threshold
;; - baseline-variance: expected/baseline variance for comparison
;; - payout-per-unit-delta: STX payout per unit variance outside bands
;; - balance: STX deposited to fund payouts
;; - realized-variance: actual variance recorded (optional)
;; - claimed: whether payout has been claimed
(define-map hedges
  { hedge-id: uint }
  {
    owner: principal,
    band-lower: uint,
    band-upper: uint,
    baseline-variance: uint,
    payout-per-unit-delta: uint,
    balance: uint,
    realized-variance: (optional uint),
    claimed: bool,
    created-at: uint
  }
)

;; Track next hedge ID
(define-data-var next-hedge-id uint u1)

;; List of all hedge IDs for enumeration
(define-data-var hedge-ids (list 200 uint) (list))

;; -----------------------------------------------------------------------------
;; Private functions
;; -----------------------------------------------------------------------------

(define-private (is-hedge-owner (hedge-id uint) (caller principal))
  (match (map-get? hedges { hedge-id: hedge-id })
    hedge (is-eq (get owner hedge) caller)
    false
  )
)

(define-private (add-hedge-id (hedge-id uint))
  (let ((current-list (var-get hedge-ids)))
    (if (is-none (index-of? current-list hedge-id))
      (var-set hedge-ids (unwrap-panic (as-max-len? (append current-list hedge-id) u200)))
      true
    )
  )
)

;; Calculate payout amount when variance exceeds bands
(define-private (calculate-payout-amount (lower uint) (upper uint) (realized uint) (payout-rate uint) (balance uint))
  (if (< realized lower)
    ;; Below lower band
    (let ((delta (- lower realized)))
      (if (> (* delta payout-rate) balance)
        balance
        (* delta payout-rate)
      )
    )
    (if (> realized upper)
      ;; Above upper band
      (let ((delta (- realized upper)))
        (if (> (* delta payout-rate) balance)
          balance
          (* delta payout-rate)
        )
      )
      ;; Within bands - no payout
      u0
    )
  )
)

;; -----------------------------------------------------------------------------
;; Read-only functions
;; -----------------------------------------------------------------------------

;; Get hedge details
(define-read-only (get-hedge (hedge-id uint))
  (ok (map-get? hedges { hedge-id: hedge-id }))
)

;; Get all hedge IDs
(define-read-only (get-all-hedge-ids)
  (ok (var-get hedge-ids))
)

;; Get next hedge ID
(define-read-only (get-next-hedge-id)
  (ok (var-get next-hedge-id))
)

;; Calculate potential payout for a hedge
(define-read-only (get-potential-payout (hedge-id uint))
  (match (map-get? hedges { hedge-id: hedge-id })
    hedge
      (match (get realized-variance hedge)
        realized
          (ok (calculate-payout-amount 
            (get band-lower hedge)
            (get band-upper hedge)
            realized
            (get payout-per-unit-delta hedge)
            (get balance hedge)))
        (ok u0)
      )
    (err ERR-HEDGE-NOT-FOUND)
  )
)

;; Check if variance is within bands
(define-read-only (is-within-bands (hedge-id uint))
  (match (map-get? hedges { hedge-id: hedge-id })
    hedge
      (match (get realized-variance hedge)
        realized
          (ok (and (>= realized (get band-lower hedge))
                   (<= realized (get band-upper hedge))))
        (err ERR-VARIANCE-NOT-SET)
      )
    (err ERR-HEDGE-NOT-FOUND)
  )
)

;; Get hedge count
(define-read-only (get-hedge-count)
  (ok (len (var-get hedge-ids)))
)

;; -----------------------------------------------------------------------------
;; Public functions
;; -----------------------------------------------------------------------------

;; Create a new hedge position
(define-public (create-hedge 
    (band-lower uint)
    (band-upper uint)
    (baseline-variance uint)
    (payout-per-unit-delta uint)
  )
  (let (
    (hedge-id (var-get next-hedge-id))
  )
    (asserts! (< band-lower band-upper) ERR-INVALID-PARAMETERS)
    (asserts! (> payout-per-unit-delta u0) ERR-INVALID-PARAMETERS)
    (asserts! (is-none (map-get? hedges { hedge-id: hedge-id })) ERR-HEDGE-EXISTS)
    
    (map-set hedges
      { hedge-id: hedge-id }
      {
        owner: tx-sender,
        band-lower: band-lower,
        band-upper: band-upper,
        baseline-variance: baseline-variance,
        payout-per-unit-delta: payout-per-unit-delta,
        balance: u0,
        realized-variance: none,
        claimed: false,
        created-at: stacks-block-height
      }
    )
    (add-hedge-id hedge-id)
    (var-set next-hedge-id (+ hedge-id u1))
    (ok hedge-id)
  )
)

;; Fund an existing hedge position
(define-public (fund-hedge (hedge-id uint) (amount uint))
  (let (
    (hedge-data (unwrap! (map-get? hedges { hedge-id: hedge-id }) ERR-HEDGE-NOT-FOUND))
  )
    (asserts! (is-hedge-owner hedge-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-PARAMETERS)
    
    ;; Transfer STX from sender to contract
    (unwrap! (stx-transfer? amount tx-sender (as-contract tx-sender)) ERR-TRANSFER-FAILED)
    
    ;; Update hedge balance
    (map-set hedges
      { hedge-id: hedge-id }
      (merge hedge-data { balance: (+ (get balance hedge-data) amount) })
    )
    (ok true)
  )
)

;; Record realized variance for a hedge
(define-public (record-realized-variance (hedge-id uint) (variance uint))
  (let (
    (hedge-data (unwrap! (map-get? hedges { hedge-id: hedge-id }) ERR-HEDGE-NOT-FOUND))
  )
    (asserts! (is-hedge-owner hedge-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (get realized-variance hedge-data)) ERR-ALREADY-CLAIMED)
    
    (map-set hedges
      { hedge-id: hedge-id }
      (merge hedge-data { realized-variance: (some variance) })
    )
    (ok true)
  )
)

;; Claim payout if variance exceeded bands
(define-public (claim-payout (hedge-id uint))
  (let (
    (hedge-data (unwrap! (map-get? hedges { hedge-id: hedge-id }) ERR-HEDGE-NOT-FOUND))
    (realized-var (unwrap! (get realized-variance hedge-data) ERR-VARIANCE-NOT-SET))
    (payout (calculate-payout-amount 
      (get band-lower hedge-data)
      (get band-upper hedge-data)
      realized-var
      (get payout-per-unit-delta hedge-data)
      (get balance hedge-data)))
  )
    (asserts! (is-hedge-owner hedge-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (get claimed hedge-data)) ERR-ALREADY-CLAIMED)
    (asserts! (> payout u0) ERR-NO-PAYOUT-DUE)
    (asserts! (>= (get balance hedge-data) payout) ERR-INSUFFICIENT-BALANCE)
    
    ;; Transfer payout from contract to owner
    (unwrap! (as-contract (stx-transfer? payout tx-sender (get owner hedge-data))) ERR-TRANSFER-FAILED)
    
    ;; Update hedge state
    (map-set hedges
      { hedge-id: hedge-id }
      (merge hedge-data {
        balance: (- (get balance hedge-data) payout),
        claimed: true
      })
    )
    (ok payout)
  )
)

;; Withdraw remaining balance (owner only, after claiming or if no payout due)
(define-public (withdraw-balance (hedge-id uint) (amount uint))
  (let (
    (hedge-data (unwrap! (map-get? hedges { hedge-id: hedge-id }) ERR-HEDGE-NOT-FOUND))
  )
    (asserts! (is-hedge-owner hedge-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (>= (get balance hedge-data) amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (> amount u0) ERR-INVALID-PARAMETERS)
    
    ;; Transfer from contract to owner
    (unwrap! (as-contract (stx-transfer? amount tx-sender (get owner hedge-data))) ERR-TRANSFER-FAILED)
    
    ;; Update balance
    (map-set hedges
      { hedge-id: hedge-id }
      (merge hedge-data { balance: (- (get balance hedge-data) amount) })
    )
    (ok true)
  )
)

