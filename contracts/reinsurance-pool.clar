(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u200))
(define-constant ERR_INSUFFICIENT_BALANCE (err u201))
(define-constant ERR_POOL_NOT_INITIALIZED (err u202))
(define-constant ERR_INVALID_AMOUNT (err u203))
(define-constant ERR_NO_CONTRIBUTIONS (err u204))

(define-data-var pool-total uint u0)
(define-data-var pool-initialized bool false)
(define-data-var yield-rate uint u500)
(define-data-var last-yield-distribution uint u0)

(define-map pool-contributions
  { farmer: principal }
  { 
    total-contributed: uint,
    last-claim-block: uint,
    accumulated-yield: uint
  }
)

(define-map contribution-history
  { farmer: principal, block-height: uint }
  { amount: uint }
)

(define-public (initialize-pool)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (not (var-get pool-initialized)) ERR_POOL_NOT_INITIALIZED)
    (var-set pool-initialized true)
    (var-set last-yield-distribution stacks-block-height)
    (ok true)
  )
)

(define-public (contribute-to-pool (amount uint))
  (let
    (
      (current-contribution (default-to 
        { total-contributed: u0, last-claim-block: stacks-block-height, accumulated-yield: u0 }
        (map-get? pool-contributions { farmer: tx-sender })
      ))
    )
    (asserts! (var-get pool-initialized) ERR_POOL_NOT_INITIALIZED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (>= (stx-get-balance tx-sender) amount) ERR_INSUFFICIENT_BALANCE)
    
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    (map-set pool-contributions
      { farmer: tx-sender }
      {
        total-contributed: (+ (get total-contributed current-contribution) amount),
        last-claim-block: (get last-claim-block current-contribution),
        accumulated-yield: (get accumulated-yield current-contribution)
      }
    )
    
    (map-set contribution-history
      { farmer: tx-sender, block-height: stacks-block-height }
      { amount: amount }
    )
    
    (var-set pool-total (+ (var-get pool-total) amount))
    (ok amount)
  )
)

(define-public (claim-yield)
  (let
    (
      (farmer-data (unwrap! (map-get? pool-contributions { farmer: tx-sender }) ERR_NO_CONTRIBUTIONS))
      (blocks-elapsed (- stacks-block-height (get last-claim-block farmer-data)))
      (yield-amount (calculate-farmer-yield 
        (get total-contributed farmer-data) 
        blocks-elapsed
      ))
    )
    (asserts! (> yield-amount u0) ERR_INSUFFICIENT_BALANCE)
    (asserts! (>= (var-get pool-total) yield-amount) ERR_INSUFFICIENT_BALANCE)
    
    (try! (as-contract (stx-transfer? yield-amount tx-sender tx-sender)))
    
    (map-set pool-contributions
      { farmer: tx-sender }
      (merge farmer-data {
        last-claim-block: stacks-block-height,
        accumulated-yield: (+ (get accumulated-yield farmer-data) yield-amount)
      })
    )
    
    (var-set pool-total (- (var-get pool-total) yield-amount))
    (ok yield-amount)
  )
)

(define-private (calculate-farmer-yield (contribution uint) (blocks-elapsed uint))
  (let
    (
      (annual-blocks u52560)
      (time-factor (/ (* blocks-elapsed u10000) annual-blocks))
      (base-yield (/ (* contribution (var-get yield-rate)) u10000))
    )
    (/ (* base-yield time-factor) u10000)
  )
)

(define-public (set-yield-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (and (>= new-rate u100) (<= new-rate u2000)) ERR_INVALID_AMOUNT)
    (var-set yield-rate new-rate)
    (ok true)
  )
)

(define-read-only (get-pool-stats)
  { 
    total: (var-get pool-total),
    yield-rate: (var-get yield-rate),
    initialized: (var-get pool-initialized)
  }
)

(define-read-only (get-farmer-contribution (farmer principal))
  (map-get? pool-contributions { farmer: farmer })
)

(define-read-only (calculate-pending-yield (farmer principal))
  (match (map-get? pool-contributions { farmer: farmer })
    farmer-data (let
      (
        (blocks-elapsed (- stacks-block-height (get last-claim-block farmer-data)))
      )
      (calculate-farmer-yield (get total-contributed farmer-data) blocks-elapsed)
    )
    u0
  )
)
