(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u400))
(define-constant ERR_INSUFFICIENT_BALANCE (err u401))
(define-constant ERR_INVALID_AMOUNT (err u402))
(define-constant ERR_NO_CONTRIBUTIONS (err u403))
(define-constant ERR_REQUEST_EXISTS (err u404))
(define-constant ERR_REQUEST_NOT_FOUND (err u405))
(define-constant ERR_ALREADY_VOTED (err u406))
(define-constant ERR_VOTING_ENDED (err u407))
(define-constant ERR_INSUFFICIENT_VOTES (err u408))

(define-data-var fund-total uint u0)
(define-data-var request-counter uint u0)
(define-data-var minimum-contribution uint u10000)
(define-data-var voting-period-blocks uint u1440)

(define-map farmer-contributions
  { farmer: principal }
  {
    total-contributed: uint,
    voting-power: uint,
    join-block: uint
  }
)

(define-map relief-requests
  { request-id: uint }
  {
    requester: principal,
    location: (string-ascii 100),
    event-severity: uint,
    requested-amount: uint,
    votes-for: uint,
    votes-against: uint,
    created-block: uint,
    approved: bool,
    disbursed: bool
  }
)

(define-map farmer-votes
  { request-id: uint, farmer: principal }
  { vote: bool }
)

(define-public (contribute-to-fund (amount uint))
  (let
    (
      (current-data (default-to
        { total-contributed: u0, voting-power: u0, join-block: stacks-block-height }
        (map-get? farmer-contributions { farmer: tx-sender })
      ))
    )
    (asserts! (>= amount (var-get minimum-contribution)) ERR_INVALID_AMOUNT)
    (asserts! (>= (stx-get-balance tx-sender) amount) ERR_INSUFFICIENT_BALANCE)
    
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    (map-set farmer-contributions
      { farmer: tx-sender }
      {
        total-contributed: (+ (get total-contributed current-data) amount),
        voting-power: (+ (get voting-power current-data) (/ amount u1000)),
        join-block: (get join-block current-data)
      }
    )
    
    (var-set fund-total (+ (var-get fund-total) amount))
    (ok amount)
  )
)

(define-public (request-disaster-relief
  (location (string-ascii 100))
  (event-severity uint)
  (requested-amount uint)
)
  (let
    (
      (request-id (+ (var-get request-counter) u1))
    )
    (asserts! (is-some (map-get? farmer-contributions { farmer: tx-sender })) ERR_NO_CONTRIBUTIONS)
    (asserts! (and (>= event-severity u8) (<= event-severity u10)) ERR_INVALID_AMOUNT)
    (asserts! (> requested-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (<= requested-amount (/ (var-get fund-total) u10)) ERR_INVALID_AMOUNT)
    
    (map-set relief-requests
      { request-id: request-id }
      {
        requester: tx-sender,
        location: location,
        event-severity: event-severity,
        requested-amount: requested-amount,
        votes-for: u0,
        votes-against: u0,
        created-block: stacks-block-height,
        approved: false,
        disbursed: false
      }
    )
    
    (var-set request-counter request-id)
    (ok request-id)
  )
)

(define-public (vote-on-request (request-id uint) (support bool))
  (let
    (
      (request (unwrap! (map-get? relief-requests { request-id: request-id }) ERR_REQUEST_NOT_FOUND))
      (voter-data (unwrap! (map-get? farmer-contributions { farmer: tx-sender }) ERR_NO_CONTRIBUTIONS))
      (voting-power (get voting-power voter-data))
    )
    (asserts! (is-none (map-get? farmer-votes { request-id: request-id, farmer: tx-sender })) ERR_ALREADY_VOTED)
    (asserts! (< (- stacks-block-height (get created-block request)) (var-get voting-period-blocks)) ERR_VOTING_ENDED)
    
    (map-set farmer-votes
      { request-id: request-id, farmer: tx-sender }
      { vote: support }
    )
    
    (map-set relief-requests
      { request-id: request-id }
      (merge request {
        votes-for: (if support (+ (get votes-for request) voting-power) (get votes-for request)),
        votes-against: (if support (get votes-against request) (+ (get votes-against request) voting-power))
      })
    )
    
    (ok true)
  )
)

(define-public (disburse-relief (request-id uint))
  (let
    (
      (request (unwrap! (map-get? relief-requests { request-id: request-id }) ERR_REQUEST_NOT_FOUND))
    )
    (asserts! (>= (- stacks-block-height (get created-block request)) (var-get voting-period-blocks)) ERR_VOTING_ENDED)
    (asserts! (not (get disbursed request)) ERR_INVALID_AMOUNT)
    (asserts! (> (get votes-for request) (get votes-against request)) ERR_INSUFFICIENT_VOTES)
    (asserts! (>= (var-get fund-total) (get requested-amount request)) ERR_INSUFFICIENT_BALANCE)
    
    (try! (as-contract (stx-transfer? (get requested-amount request) tx-sender (get requester request))))
    
    (map-set relief-requests
      { request-id: request-id }
      (merge request { approved: true, disbursed: true })
    )
    
    (var-set fund-total (- (var-get fund-total) (get requested-amount request)))
    (ok (get requested-amount request))
  )
)

(define-read-only (get-fund-stats)
  {
    total: (var-get fund-total),
    minimum-contribution: (var-get minimum-contribution),
    voting-period: (var-get voting-period-blocks)
  }
)

(define-read-only (get-farmer-status (farmer principal))
  (map-get? farmer-contributions { farmer: farmer })
)

(define-read-only (get-relief-request (request-id uint))
  (map-get? relief-requests { request-id: request-id })
)

(define-read-only (get-voter-choice (request-id uint) (farmer principal))
  (map-get? farmer-votes { request-id: request-id, farmer: farmer })
)
