(define-constant ERR_TRANSFER_NOT_AUTHORIZED (err u200))
(define-constant ERR_TRANSFER_NOT_FOUND (err u201))
(define-constant ERR_POLICY_NOT_TRANSFERABLE (err u202))
(define-constant ERR_INVALID_TRANSFER_PRICE (err u203))
(define-constant ERR_TRANSFER_TO_SELF (err u204))
(define-constant ERR_LISTING_EXISTS (err u205))
(define-constant ERR_POLICY_NOT_FOUND (err u206))
(define-constant ERR_INSUFFICIENT_FUNDS (err u207))
(define-constant CONTRACT_OWNER tx-sender)

(define-map policy-transfers
  { policy-id: uint }
  {
    from-farmer: principal,
    to-farmer: (optional principal),
    transfer-price: uint,
    is-public-listing: bool,
    expiry-block: uint,
    initiated-block: uint
  }
)

(define-map transfer-history
  { policy-id: uint, transfer-index: uint }
  {
    from-farmer: principal,
    to-farmer: principal,
    transfer-price: uint,
    transfer-block: uint
  }
)

(define-data-var transfer-fee-rate uint u250)

(define-public (initiate-policy-transfer
  (policy-id uint)
  (to-farmer (optional principal))
  (transfer-price uint)
  (expiry-blocks uint)
)
  (begin
    (asserts! (> transfer-price u0) ERR_INVALID_TRANSFER_PRICE)
    (asserts! (> expiry-blocks u0) ERR_INVALID_TRANSFER_PRICE)
    (asserts! (is-none (map-get? policy-transfers { policy-id: policy-id })) ERR_LISTING_EXISTS)
    
    (map-set policy-transfers
      { policy-id: policy-id }
      {
        from-farmer: tx-sender,
        to-farmer: to-farmer,
        transfer-price: transfer-price,
        is-public-listing: (is-none to-farmer),
        expiry-block: (+ stacks-block-height expiry-blocks),
        initiated-block: stacks-block-height
      }
    )
    (ok true)
  )
)

(define-public (accept-policy-transfer (policy-id uint))
  (let
    (
      (transfer-data (unwrap! (map-get? policy-transfers { policy-id: policy-id }) ERR_TRANSFER_NOT_FOUND))
      (transfer-fee (/ (* (get transfer-price transfer-data) (var-get transfer-fee-rate)) u10000))
      (seller-amount (- (get transfer-price transfer-data) transfer-fee))
    )
    (asserts! (< stacks-block-height (get expiry-block transfer-data)) ERR_POLICY_NOT_TRANSFERABLE)
    (asserts! (not (is-eq tx-sender (get from-farmer transfer-data))) ERR_TRANSFER_TO_SELF)
    (asserts! (or 
      (get is-public-listing transfer-data)
      (is-eq (some tx-sender) (get to-farmer transfer-data))
    ) ERR_TRANSFER_NOT_AUTHORIZED)
    (asserts! (>= (stx-get-balance tx-sender) (get transfer-price transfer-data)) ERR_INSUFFICIENT_FUNDS)
    
    (try! (stx-transfer? seller-amount tx-sender (get from-farmer transfer-data)))
    (try! (stx-transfer? transfer-fee tx-sender CONTRACT_OWNER))
    
    (let
      (
        (history-count (get-transfer-count policy-id))
      )
      (map-set transfer-history
        { policy-id: policy-id, transfer-index: history-count }
        {
          from-farmer: (get from-farmer transfer-data),
          to-farmer: tx-sender,
          transfer-price: (get transfer-price transfer-data),
          transfer-block: stacks-block-height
        }
      )
    )
    
    (map-delete policy-transfers { policy-id: policy-id })
    (ok true)
  )
)

(define-private (get-transfer-count (policy-id uint))
  (+ 
    (if (is-some (map-get? transfer-history { policy-id: policy-id, transfer-index: u0 })) u1 u0)
    (if (is-some (map-get? transfer-history { policy-id: policy-id, transfer-index: u1 })) u1 u0)
    (if (is-some (map-get? transfer-history { policy-id: policy-id, transfer-index: u2 })) u1 u0)
    (if (is-some (map-get? transfer-history { policy-id: policy-id, transfer-index: u3 })) u1 u0)
    (if (is-some (map-get? transfer-history { policy-id: policy-id, transfer-index: u4 })) u1 u0)
  )
)

(define-read-only (get-policy-transfer (policy-id uint))
  (map-get? policy-transfers { policy-id: policy-id })
)

(define-read-only (get-transfer-history (policy-id uint) (transfer-index uint))
  (map-get? transfer-history { policy-id: policy-id, transfer-index: transfer-index })
)

(define-read-only (get-transfer-fee-rate)
  (var-get transfer-fee-rate)
)

(define-public (set-transfer-fee-rate (rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_TRANSFER_NOT_AUTHORIZED)
    (asserts! (<= rate u1000) ERR_INVALID_TRANSFER_PRICE)
    (var-set transfer-fee-rate rate)
    (ok true)
  )
)

(define-public (cancel-transfer-listing (policy-id uint))
  (let
    (
      (transfer-data (unwrap! (map-get? policy-transfers { policy-id: policy-id }) ERR_TRANSFER_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get from-farmer transfer-data)) ERR_TRANSFER_NOT_AUTHORIZED)
    (map-delete policy-transfers { policy-id: policy-id })
    (ok true)
  )
)
