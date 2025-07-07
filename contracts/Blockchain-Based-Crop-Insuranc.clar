(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_INVALID_POLICY (err u101))
(define-constant ERR_INSUFFICIENT_FUNDS (err u102))
(define-constant ERR_POLICY_EXISTS (err u103))
(define-constant ERR_POLICY_NOT_FOUND (err u104))
(define-constant ERR_POLICY_EXPIRED (err u105))
(define-constant ERR_CLAIM_ALREADY_PROCESSED (err u106))
(define-constant ERR_INVALID_WEATHER_DATA (err u107))
(define-constant ERR_NOT_ORACLE (err u108))

(define-constant ERR_INVALID_RISK_SCORE (err u109))
(define-constant ERR_LOCATION_NOT_ASSESSED (err u110))
(define-constant ERR_CROP_NOT_SUPPORTED (err u111))


(define-data-var contract-balance uint u0)
(define-data-var policy-counter uint u0)
(define-data-var oracle-address (optional principal) none)

(define-map policies
  { policy-id: uint }
  {
    farmer: principal,
    crop-type: (string-ascii 50),
    coverage-amount: uint,
    premium-paid: uint,
    start-block: uint,
    end-block: uint,
    location: (string-ascii 100),
    is-active: bool,
    claim-processed: bool
  }
)

(define-map weather-events
  { event-id: uint }
  {
    location: (string-ascii 100),
    event-type: (string-ascii 20),
    severity: uint,
    stacks-block-height: uint,
    verified: bool
  }
)

(define-map farmer-policies
  { farmer: principal }
  { policy-ids: (list 10 uint) }
)

(define-data-var event-counter uint u0)

(define-public (set-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (var-set oracle-address (some oracle))
    (ok true)
  )
)

(define-public (purchase-policy 
  (crop-type (string-ascii 50))
  (coverage-amount uint)
  (premium uint)
  (duration-blocks uint)
  (location (string-ascii 100))
)
  (let
    (
      (policy-id (+ (var-get policy-counter) u1))
      (current-policies (default-to { policy-ids: (list) } (map-get? farmer-policies { farmer: tx-sender })))
    )
    (asserts! (> coverage-amount u0) ERR_INVALID_POLICY)
    (asserts! (> premium u0) ERR_INVALID_POLICY)
    (asserts! (> duration-blocks u0) ERR_INVALID_POLICY)
    (asserts! (>= (stx-get-balance tx-sender) premium) ERR_INSUFFICIENT_FUNDS)
    
    (try! (stx-transfer? premium tx-sender (as-contract tx-sender)))
    
    (map-set policies
      { policy-id: policy-id }
      {
        farmer: tx-sender,
        crop-type: crop-type,
        coverage-amount: coverage-amount,
        premium-paid: premium,
        start-block: stacks-block-height,
        end-block: (+ stacks-block-height duration-blocks),
        location: location,
        is-active: true,
        claim-processed: false
      }
    )
    
    (map-set farmer-policies
      { farmer: tx-sender }
      { policy-ids: (unwrap! (as-max-len? (append (get policy-ids current-policies) policy-id) u10) ERR_INVALID_POLICY) }
    )
    
    (var-set policy-counter policy-id)
    (var-set contract-balance (+ (var-get contract-balance) premium))
    (ok policy-id)
  )
)

(define-public (report-weather-event
  (location (string-ascii 100))
  (event-type (string-ascii 20))
  (severity uint)
)
  (let
    (
      (event-id (+ (var-get event-counter) u1))
    )
    (asserts! (is-some (var-get oracle-address)) ERR_NOT_ORACLE)
    (asserts! (is-eq tx-sender (unwrap-panic (var-get oracle-address))) ERR_NOT_ORACLE)
    (asserts! (and (>= severity u1) (<= severity u10)) ERR_INVALID_WEATHER_DATA)
    
    (map-set weather-events
      { event-id: event-id }
      {
        location: location,
        event-type: event-type,
        severity: severity,
        stacks-block-height: stacks-block-height,
        verified: true
      }
    )
    
    (var-set event-counter event-id)
    (ok event-id)
  )
)

(define-public (process-claim (policy-id uint) (event-id uint))
  (let
    (
      (policy (unwrap! (map-get? policies { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
      (weather-event (unwrap! (map-get? weather-events { event-id: event-id }) ERR_INVALID_WEATHER_DATA))
    )
    (asserts! (is-eq (get farmer policy) tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (get is-active policy) ERR_INVALID_POLICY)
    (asserts! (not (get claim-processed policy)) ERR_CLAIM_ALREADY_PROCESSED)
    (asserts! (< stacks-block-height (get end-block policy)) ERR_POLICY_EXPIRED)
    (asserts! (get verified weather-event) ERR_INVALID_WEATHER_DATA)
    (asserts! (is-eq (get location policy) (get location weather-event)) ERR_INVALID_WEATHER_DATA)
    (asserts! (>= (get severity weather-event) u7) ERR_INVALID_WEATHER_DATA)
    
    (let
      (
        (payout-amount (calculate-payout (get coverage-amount policy) (get severity weather-event)))
      )
      (asserts! (>= (var-get contract-balance) payout-amount) ERR_INSUFFICIENT_FUNDS)
      
      (try! (as-contract (stx-transfer? payout-amount tx-sender (get farmer policy))))
      
      (map-set policies
        { policy-id: policy-id }
        (merge policy { claim-processed: true, is-active: false })
      )
      
      (var-set contract-balance (- (var-get contract-balance) payout-amount))
      (ok payout-amount)
    )
  )
)

(define-private (calculate-payout (coverage-amount uint) (severity uint))
  (if (>= severity u9)
    coverage-amount
    (if (>= severity u8)
      (/ (* coverage-amount u75) u100)
      (/ (* coverage-amount u50) u100)
    )
  )
)

(define-public (cancel-policy (policy-id uint))
  (let
    (
      (policy (unwrap! (map-get? policies { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
    )
    (asserts! (is-eq (get farmer policy) tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (get is-active policy) ERR_INVALID_POLICY)
    (asserts! (not (get claim-processed policy)) ERR_CLAIM_ALREADY_PROCESSED)
    
    (let
      (
        (refund-amount (/ (get premium-paid policy) u2))
      )
      (try! (as-contract (stx-transfer? refund-amount tx-sender (get farmer policy))))
      
      (map-set policies
        { policy-id: policy-id }
        (merge policy { is-active: false })
      )
      
      (var-set contract-balance (- (var-get contract-balance) refund-amount))
      (ok refund-amount)
    )
  )
)

(define-public (fund-contract (amount uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set contract-balance (+ (var-get contract-balance) amount))
    (ok true)
  )
)

(define-read-only (get-policy (policy-id uint))
  (map-get? policies { policy-id: policy-id })
)

(define-read-only (get-weather-event (event-id uint))
  (map-get? weather-events { event-id: event-id })
)

(define-read-only (get-farmer-policies (farmer principal))
  (map-get? farmer-policies { farmer: farmer })
)

(define-read-only (get-contract-balance)
  (var-get contract-balance)
)

(define-read-only (get-policy-count)
  (var-get policy-counter)
)

(define-read-only (get-event-count)
  (var-get event-counter)
)

(define-read-only (get-oracle)
  (var-get oracle-address)
)

(define-read-only (is-policy-eligible-for-claim (policy-id uint) (event-id uint))
  (match (map-get? policies { policy-id: policy-id })
    policy (match (map-get? weather-events { event-id: event-id })
      weather-event (and
        (get is-active policy)
        (not (get claim-processed policy))
        (< stacks-block-height (get end-block policy))
        (get verified weather-event)
        (is-eq (get location policy) (get location weather-event))
        (>= (get severity weather-event) u7)
      )
      false
    )
    false
  )
)

(define-map location-risk-scores
  { location: (string-ascii 100) }
  { 
    risk-score: uint,
    historical-events: uint,
    last-updated: uint
  }
)

(define-map crop-risk-multipliers
  { crop-type: (string-ascii 50) }
  { 
    base-multiplier: uint,
    volatility-score: uint
  }
)

(define-data-var base-premium-rate uint u100)

(define-public (update-location-risk 
  (location (string-ascii 100))
  (risk-score uint)
  (historical-events uint)
)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (and (>= risk-score u1) (<= risk-score u100)) ERR_INVALID_RISK_SCORE)
    
    (map-set location-risk-scores
      { location: location }
      {
        risk-score: risk-score,
        historical-events: historical-events,
        last-updated: stacks-block-height
      }
    )
    (ok true)
  )
)

(define-public (set-crop-risk-multiplier
  (crop-type (string-ascii 50))
  (base-multiplier uint)
  (volatility-score uint)
)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (and (>= base-multiplier u50) (<= base-multiplier u200)) ERR_INVALID_RISK_SCORE)
    (asserts! (and (>= volatility-score u1) (<= volatility-score u10)) ERR_INVALID_RISK_SCORE)
    
    (map-set crop-risk-multipliers
      { crop-type: crop-type }
      {
        base-multiplier: base-multiplier,
        volatility-score: volatility-score
      }
    )
    (ok true)
  )
)

(define-public (calculate-recommended-premium
  (coverage-amount uint)
  (crop-type (string-ascii 50))
  (location (string-ascii 100))
  (duration-blocks uint)
)
  (let
    (
      (location-data (unwrap! (map-get? location-risk-scores { location: location }) ERR_LOCATION_NOT_ASSESSED))
      (crop-data (unwrap! (map-get? crop-risk-multipliers { crop-type: crop-type }) ERR_CROP_NOT_SUPPORTED))
      (base-premium (/ (* coverage-amount (var-get base-premium-rate)) u10000))
      (risk-adjustment (/ (* base-premium (get risk-score location-data)) u100))
      (crop-adjustment (/ (* risk-adjustment (get base-multiplier crop-data)) u100))
      (duration-factor (/ (* duration-blocks u100) u52560))
      (final-premium (/ (* crop-adjustment duration-factor) u100))
    )
    (ok final-premium)
  )
)

(define-read-only (get-location-risk (location (string-ascii 100)))
  (map-get? location-risk-scores { location: location })
)

(define-read-only (get-crop-risk-multiplier (crop-type (string-ascii 50)))
  (map-get? crop-risk-multipliers { crop-type: crop-type })
)

(define-read-only (get-base-premium-rate)
  (var-get base-premium-rate)
)

(define-public (set-base-premium-rate (rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (and (>= rate u50) (<= rate u500)) ERR_INVALID_RISK_SCORE)
    (var-set base-premium-rate rate)
    (ok true)
  )
)