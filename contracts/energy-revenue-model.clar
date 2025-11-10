;; energy-revenue-model
;; Price x volume revenue calculator and exposure helpers to reason about energy-revenue
;; under inflow-driven volumes. Provides pure read-only functions for off-chain analytics.

;; -----------------------------------------------------------------------------
;; Constants
;; -----------------------------------------------------------------------------

(define-constant ERR-INVALID-INPUT (err u200))
(define-constant ERR-LIST-MISMATCH (err u201))
(define-constant ERR-DIVISION-BY-ZERO (err u202))
(define-constant ERR-OVERFLOW (err u203))

;; Scaling factor for precision (basis points)
(define-constant PRECISION u10000)

;; -----------------------------------------------------------------------------
;; Data structures
;; -----------------------------------------------------------------------------

;; No state storage - all functions are pure read-only

;; -----------------------------------------------------------------------------
;; Private helper functions
;; -----------------------------------------------------------------------------

;; Multiply two numbers with overflow protection
(define-private (safe-multiply (a uint) (b uint))
  (let ((result (* a b)))
    (if (and (> a u0) (> (/ result a) u0))
      (ok result)
      (err ERR-OVERFLOW)
    )
  )
)

;; Add two uints from a fold accumulator
(define-private (sum-uint (item uint) (acc uint))
  (+ acc item)
)

;; Calculate product of price and volume
(define-private (revenue-item (price uint) (volume uint))
  (* price volume)
)

;; Fold helper for summing revenues
(define-private (sum-revenues (pair {price: uint, volume: uint}) (acc uint))
  (+ acc (* (get price pair) (get volume pair)))
)

;; Calculate squared difference from mean
(define-private (squared-diff (value uint) (mean uint))
  (let ((diff (if (>= value mean) (- value mean) (- mean value))))
    (* diff diff)
  )
)

;; -----------------------------------------------------------------------------
;; Read-only calculation functions
;; -----------------------------------------------------------------------------

;; Calculate total revenue from parallel lists of prices and volumes
;; Prices and volumes should be in same units (e.g. $/MWh and MWh)
(define-read-only (calculate-total-revenue 
    (prices (list 50 uint))
    (volumes (list 50 uint))
  )
  (let (
    (price-len (len prices))
    (volume-len (len volumes))
  )
    (asserts! (is-eq price-len volume-len) ERR-LIST-MISMATCH)
    (asserts! (> price-len u0) ERR-INVALID-INPUT)
    
    (ok (fold + (map revenue-item prices volumes) u0))
  )
)

;; Calculate average revenue per unit
(define-read-only (calculate-average-revenue
    (prices (list 50 uint))
    (volumes (list 50 uint))
  )
  (let (
    (total-volume (fold sum-uint volumes u0))
    (total-revenue-result (calculate-total-revenue prices volumes))
  )
    (asserts! (> total-volume u0) ERR-DIVISION-BY-ZERO)
    (match total-revenue-result
      total-rev (ok (/ total-rev total-volume))
      err-val (err err-val)
    )
  )
)

;; Calculate sum of a list
(define-read-only (sum-list (values (list 100 uint)))
  (ok (fold sum-uint values u0))
)

;; Calculate mean of a list
(define-read-only (calculate-mean (values (list 100 uint)))
  (let (
    (count (len values))
    (total (fold sum-uint values u0))
  )
    (asserts! (> count u0) ERR-INVALID-INPUT)
    (ok (/ total count))
  )
)

;; Calculate variance of a list (sample variance)
(define-read-only (calculate-variance (values (list 100 uint)))
  (let (
    (count (len values))
    (mean-result (calculate-mean values))
  )
    (asserts! (> count u1) ERR-INVALID-INPUT)
    (match mean-result
      mean-val
        (let (
          (squared-diffs (map squared-diff values (list mean-val mean-val mean-val mean-val mean-val 
            mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val
            mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val
            mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val
            mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val
            mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val
            mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val
            mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val
            mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val
            mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val
            mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val mean-val)))
          (sum-squared-diffs (fold sum-uint squared-diffs u0))
        )
          (ok (/ sum-squared-diffs (- count u1)))
        )
      err-val (err err-val)
    )
  )
)

;; Calculate standard deviation (approximated as variance for simplicity)
;; Returns variance scaled by PRECISION
(define-read-only (calculate-dispersion (values (list 100 uint)))
  (let (
    (mean-result (calculate-mean values))
    (variance-result (calculate-variance values))
  )
    (match mean-result
      mean-val
        (begin
          (asserts! (> mean-val u0) ERR-DIVISION-BY-ZERO)
          (match variance-result
            var-val
              ;; Return variance scaled by precision
              (ok (/ (* var-val PRECISION) mean-val))
            err-val (err err-val)
          )
        )
      err-val (err err-val)
    )
  )
)

;; Calculate relative variance (variance / mean)
;; Useful for comparing volatility across different scales
(define-read-only (calculate-relative-variance (values (list 100 uint)))
  (calculate-dispersion values)
)

;; Calculate revenue exposure given reservoir constraints
;; max-capacity: maximum reservoir storage
;; current-level: current water level
;; inflow-forecast: expected inflow
;; min-operational: minimum level for operations
(define-read-only (calculate-available-energy
    (max-capacity uint)
    (current-level uint)
    (inflow-forecast uint)
    (min-operational uint)
  )
  (let (
    (total-available (+ current-level inflow-forecast))
    (usable-water (if (> total-available min-operational)
                    (- total-available min-operational)
                    u0))
    (constrained-water (if (> usable-water max-capacity)
                         max-capacity
                         usable-water))
  )
    (asserts! (>= max-capacity min-operational) ERR-INVALID-INPUT)
    (ok constrained-water)
  )
)

;; Calculate revenue from available energy and price forecast
(define-read-only (calculate-constrained-revenue
    (available-energy uint)
    (price-forecast uint)
  )
  (ok (* available-energy price-forecast))
)

