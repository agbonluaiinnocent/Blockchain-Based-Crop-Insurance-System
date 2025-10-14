(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u300))
(define-constant ERR_INVALID_POINTS (err u301))
(define-constant ERR_NO_FARMER_RECORD (err u302))
(define-constant ERR_INVALID_TIER (err u303))

(define-constant TIER_BRONZE u0)
(define-constant TIER_SILVER u1)
(define-constant TIER_GOLD u2)
(define-constant TIER_PLATINUM u3)

(define-constant POINTS_POLICY_PURCHASE u100)
(define-constant POINTS_CLAIM_FREE_COMPLETION u500)
(define-constant POINTS_CONSECUTIVE_BONUS u1000)

(define-map farmer-loyalty
  { farmer: principal }
  {
    total-points: uint,
    tier: uint,
    policies-completed: uint,
    consecutive-claim-free: uint,
    last-activity-block: uint
  }
)

(define-map tier-benefits
  { tier: uint }
  { discount-rate: uint }
)

(define-public (initialize-tiers)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (map-set tier-benefits { tier: TIER_BRONZE } { discount-rate: u0 })
    (map-set tier-benefits { tier: TIER_SILVER } { discount-rate: u500 })
    (map-set tier-benefits { tier: TIER_GOLD } { discount-rate: u1000 })
    (map-set tier-benefits { tier: TIER_PLATINUM } { discount-rate: u1500 })
    (ok true)
  )
)

(define-public (award-policy-purchase-points (farmer principal))
  (let
    (
      (farmer-data (default-to
        { total-points: u0, tier: TIER_BRONZE, policies-completed: u0, consecutive-claim-free: u0, last-activity-block: u0 }
        (map-get? farmer-loyalty { farmer: farmer })
      ))
      (new-points (+ (get total-points farmer-data) POINTS_POLICY_PURCHASE))
    )
    (map-set farmer-loyalty
      { farmer: farmer }
      (merge farmer-data {
        total-points: new-points,
        tier: (calculate-tier new-points),
        last-activity-block: stacks-block-height
      })
    )
    (ok new-points)
  )
)

(define-public (award-claim-free-completion (farmer principal))
  (let
    (
      (farmer-data (unwrap! (map-get? farmer-loyalty { farmer: farmer }) ERR_NO_FARMER_RECORD))
      (new-consecutive (+ (get consecutive-claim-free farmer-data) u1))
      (bonus-points (if (>= new-consecutive u3) POINTS_CONSECUTIVE_BONUS u0))
      (new-points (+ (+ (get total-points farmer-data) POINTS_CLAIM_FREE_COMPLETION) bonus-points))
    )
    (map-set farmer-loyalty
      { farmer: farmer }
      {
        total-points: new-points,
        tier: (calculate-tier new-points),
        policies-completed: (+ (get policies-completed farmer-data) u1),
        consecutive-claim-free: new-consecutive,
        last-activity-block: stacks-block-height
      }
    )
    (ok new-points)
  )
)

(define-public (reset-consecutive-streak (farmer principal))
  (let
    (
      (farmer-data (unwrap! (map-get? farmer-loyalty { farmer: farmer }) ERR_NO_FARMER_RECORD))
    )
    (map-set farmer-loyalty
      { farmer: farmer }
      (merge farmer-data { consecutive-claim-free: u0 })
    )
    (ok true)
  )
)

(define-private (calculate-tier (points uint))
  (if (>= points u6000)
    TIER_PLATINUM
    (if (>= points u3000)
      TIER_GOLD
      (if (>= points u1000)
        TIER_SILVER
        TIER_BRONZE
      )
    )
  )
)

(define-read-only (get-farmer-loyalty (farmer principal))
  (map-get? farmer-loyalty { farmer: farmer })
)

(define-read-only (get-discount-rate (farmer principal))
  (match (map-get? farmer-loyalty { farmer: farmer })
    farmer-data (match (map-get? tier-benefits { tier: (get tier farmer-data) })
      benefit (some (get discount-rate benefit))
      none
    )
    none
  )
)

(define-read-only (calculate-discounted-premium (farmer principal) (base-premium uint))
  (match (get-discount-rate farmer)
    discount-rate (ok (- base-premium (/ (* base-premium discount-rate) u10000)))
    (ok base-premium)
  )
)

(define-read-only (get-tier-name (tier uint))
  (if (is-eq tier TIER_PLATINUM)
    "Platinum"
    (if (is-eq tier TIER_GOLD)
      "Gold"
      (if (is-eq tier TIER_SILVER)
        "Silver"
        "Bronze"
      )
    )
  )
)
