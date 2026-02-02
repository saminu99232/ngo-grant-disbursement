;; NGO Grant Disbursement System
;; A milestone-based fund distribution platform for transparent NGO grant management

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-status (err u105))
(define-constant err-insufficient-funds (err u106))
(define-constant err-milestone-not-completed (err u107))
(define-constant err-already-verified (err u108))
(define-constant err-contract-paused (err u109))
(define-constant err-invalid-milestone (err u110))
(define-constant err-not-verifier (err u111))
(define-constant err-invalid-proposal (err u112))

;; Data Variables
(define-data-var proposal-nonce uint u0)
(define-data-var milestone-nonce uint u0)
(define-data-var contract-paused bool false)
(define-data-var total-grants-issued uint u0)
(define-data-var total-funds-disbursed uint u0)

;; Proposal Status: 0=Pending, 1=Approved, 2=Rejected, 3=Active, 4=Completed, 5=Cancelled
;; Milestone Status: 0=Pending, 1=InProgress, 2=Submitted, 3=Verified, 4=Rejected

;; Data Maps
(define-map proposals
  uint
  {
    ngo-address: principal,
    title: (string-ascii 100),
    description: (string-utf8 500),
    total-amount: uint,
    raised-amount: uint,
    released-amount: uint,
    withdrawn-amount: uint,
    milestone-count: uint,
    verified-milestones: uint,
    status: uint,
    created-at: uint,
    approved-at: uint
  }
)

(define-map milestones
  uint
  {
    proposal-id: uint,
    milestone-number: uint,
    description: (string-utf8 300),
    target-amount: uint,
    released-amount: uint,
    status: uint,
    evidence-url: (string-utf8 200),
    submitted-at: uint,
    verified-at: uint,
    verified-by: (optional principal)
  }
)

(define-map verifiers principal bool)

(define-map donations
  { donor: principal, proposal-id: uint }
  { amount: uint, timestamp: uint }
)

(define-map ngo-profiles
  principal
  {
    name: (string-ascii 100),
    registration-number: (string-ascii 50),
    total-proposals: uint,
    total-received: uint,
    total-withdrawn: uint,
    active-proposals: uint,
    registered-at: uint
  }
)

(define-map proposal-milestones
  { proposal-id: uint, milestone-number: uint }
  uint
)

(define-map withdrawal-history
  { ngo: principal, withdrawal-id: uint }
  { proposal-id: uint, amount: uint, timestamp: uint }
)

(define-map ngo-withdrawal-count principal uint)

;; Read-only functions
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-milestone (milestone-id uint))
  (map-get? milestones milestone-id)
)

(define-read-only (get-milestone-by-proposal (proposal-id uint) (milestone-number uint))
  (match (map-get? proposal-milestones { proposal-id: proposal-id, milestone-number: milestone-number })
    milestone-id (map-get? milestones milestone-id)
    none
  )
)

(define-read-only (is-verifier (address principal))
  (default-to false (map-get? verifiers address))
)

(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

(define-read-only (get-ngo-profile (ngo principal))
  (map-get? ngo-profiles ngo)
)

(define-read-only (get-donation (donor principal) (proposal-id uint))
  (map-get? donations { donor: donor, proposal-id: proposal-id })
)

(define-read-only (get-proposal-nonce)
  (var-get proposal-nonce)
)

(define-read-only (get-milestone-nonce)
  (var-get milestone-nonce)
)

(define-read-only (get-total-grants-issued)
  (var-get total-grants-issued)
)

(define-read-only (get-total-funds-disbursed)
  (var-get total-funds-disbursed)
)

(define-read-only (get-withdrawal-history (ngo principal) (withdrawal-id uint))
  (map-get? withdrawal-history { ngo: ngo, withdrawal-id: withdrawal-id })
)

(define-read-only (get-ngo-withdrawal-count (ngo principal))
  (default-to u0 (map-get? ngo-withdrawal-count ngo))
)

;; Private functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

;; Public functions - NGO Profile Management
(define-public (register-ngo (name (string-ascii 100)) (registration-number (string-ascii 50)))
  (let
    (
      (existing-profile (map-get? ngo-profiles tx-sender))
    )
    (asserts! (is-none existing-profile) err-already-exists)
    (ok (map-set ngo-profiles tx-sender {
      name: name,
      registration-number: registration-number,
      total-proposals: u0,
      total-received: u0,
      total-withdrawn: u0,
      active-proposals: u0,
      registered-at: burn-block-height
    }))
  )
)

;; Public functions - Proposal Management
(define-public (submit-proposal 
  (title (string-ascii 100))
  (description (string-utf8 500))
  (total-amount uint)
  (milestone-count uint)
)
  (let
    (
      (proposal-id (+ (var-get proposal-nonce) u1))
      (ngo-profile (map-get? ngo-profiles tx-sender))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (> total-amount u0) err-invalid-amount)
    (asserts! (> milestone-count u0) err-invalid-milestone)
    (asserts! (is-some ngo-profile) err-not-found)
    
    (map-set proposals proposal-id {
      ngo-address: tx-sender,
      title: title,
      description: description,
      total-amount: total-amount,
      raised-amount: u0,
      released-amount: u0,
      withdrawn-amount: u0,
      milestone-count: milestone-count,
      verified-milestones: u0,
      status: u0,
      created-at: burn-block-height,
      approved-at: u0
    })
    
    (match ngo-profile
      profile (map-set ngo-profiles tx-sender (merge profile {
        total-proposals: (+ (get total-proposals profile) u1)
      }))
      false
    )
    
    (var-set proposal-nonce proposal-id)
    (ok proposal-id)
  )
)

(define-public (approve-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (is-eq (get status proposal) u0) err-invalid-status)
    
    (map-set proposals proposal-id (merge proposal {
      status: u1,
      approved-at: burn-block-height
    }))
    
    (var-set total-grants-issued (+ (var-get total-grants-issued) u1))
    (ok true)
  )
)

(define-public (reject-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (is-eq (get status proposal) u0) err-invalid-status)
    
    (ok (map-set proposals proposal-id (merge proposal { status: u2 })))
  )
)

;; Milestone Management
(define-public (create-milestone
  (proposal-id uint)
  (milestone-number uint)
  (description (string-utf8 300))
  (target-amount uint)
)
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
      (milestone-id (+ (var-get milestone-nonce) u1))
    )
    (asserts! (is-eq tx-sender (get ngo-address proposal)) err-unauthorized)
    (asserts! (<= milestone-number (get milestone-count proposal)) err-invalid-milestone)
    (asserts! (> target-amount u0) err-invalid-amount)
    (asserts! (is-none (map-get? proposal-milestones { proposal-id: proposal-id, milestone-number: milestone-number })) err-already-exists)
    
    (map-set milestones milestone-id {
      proposal-id: proposal-id,
      milestone-number: milestone-number,
      description: description,
      target-amount: target-amount,
      released-amount: u0,
      status: u0,
      evidence-url: u"",
      submitted-at: u0,
      verified-at: u0,
      verified-by: none
    })
    
    (map-set proposal-milestones 
      { proposal-id: proposal-id, milestone-number: milestone-number }
      milestone-id
    )
    
    (var-set milestone-nonce milestone-id)
    (ok milestone-id)
  )
)

(define-public (submit-milestone-evidence
  (proposal-id uint)
  (milestone-number uint)
  (evidence-url (string-utf8 200))
)
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
      (milestone-id (unwrap! (map-get? proposal-milestones { proposal-id: proposal-id, milestone-number: milestone-number }) err-not-found))
      (milestone (unwrap! (map-get? milestones milestone-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get ngo-address proposal)) err-unauthorized)
    (asserts! (or (is-eq (get status milestone) u0) (is-eq (get status milestone) u1)) err-invalid-status)
    
    (ok (map-set milestones milestone-id (merge milestone {
      status: u2,
      evidence-url: evidence-url,
      submitted-at: burn-block-height
    })))
  )
)

(define-public (verify-milestone
  (proposal-id uint)
  (milestone-number uint)
)
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
      (milestone-id (unwrap! (map-get? proposal-milestones { proposal-id: proposal-id, milestone-number: milestone-number }) err-not-found))
      (milestone (unwrap! (map-get? milestones milestone-id) err-not-found))
    )
    (asserts! (or (is-contract-owner) (is-verifier tx-sender)) err-not-verifier)
    (asserts! (is-eq (get status milestone) u2) err-invalid-status)
    (asserts! (<= (get target-amount milestone) (get raised-amount proposal)) err-insufficient-funds)
    
    (map-set milestones milestone-id (merge milestone {
      status: u3,
      verified-at: burn-block-height,
      verified-by: (some tx-sender),
      released-amount: (get target-amount milestone)
    }))
    
    (map-set proposals proposal-id (merge proposal {
      verified-milestones: (+ (get verified-milestones proposal) u1),
      released-amount: (+ (get released-amount proposal) (get target-amount milestone)),
      status: u3
    }))
    
    (ok true)
  )
)

(define-public (reject-milestone
  (proposal-id uint)
  (milestone-number uint)
)
  (let
    (
      (milestone-id (unwrap! (map-get? proposal-milestones { proposal-id: proposal-id, milestone-number: milestone-number }) err-not-found))
      (milestone (unwrap! (map-get? milestones milestone-id) err-not-found))
    )
    (asserts! (or (is-contract-owner) (is-verifier tx-sender)) err-not-verifier)
    (asserts! (is-eq (get status milestone) u2) err-invalid-status)
    
    (ok (map-set milestones milestone-id (merge milestone {
      status: u4,
      verified-by: (some tx-sender)
    })))
  )
)

;; Fund Management
(define-public (donate-to-proposal (proposal-id uint) (amount uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
      (existing-donation (map-get? donations { donor: tx-sender, proposal-id: proposal-id }))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (is-eq (get status proposal) u1) err-invalid-status)
    (asserts! (> amount u0) err-invalid-amount)
    
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    (map-set proposals proposal-id (merge proposal {
      raised-amount: (+ (get raised-amount proposal) amount)
    }))
    
    (match existing-donation
      donation (map-set donations 
        { donor: tx-sender, proposal-id: proposal-id }
        { amount: (+ (get amount donation) amount), timestamp: burn-block-height }
      )
      (map-set donations 
        { donor: tx-sender, proposal-id: proposal-id }
        { amount: amount, timestamp: burn-block-height }
      )
    )
    
    (ok true)
  )
)

(define-public (withdraw-funds (proposal-id uint) (amount uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
      (ngo-profile (unwrap! (map-get? ngo-profiles tx-sender) err-not-found))
      (available-amount (- (get released-amount proposal) (get withdrawn-amount proposal)))
      (withdrawal-count (get-ngo-withdrawal-count tx-sender))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (is-eq tx-sender (get ngo-address proposal)) err-unauthorized)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (<= amount available-amount) err-insufficient-funds)
    
    (try! (as-contract (stx-transfer? amount tx-sender (get ngo-address proposal))))
    
    (map-set proposals proposal-id (merge proposal {
      withdrawn-amount: (+ (get withdrawn-amount proposal) amount)
    }))
    
    (map-set ngo-profiles tx-sender (merge ngo-profile {
      total-withdrawn: (+ (get total-withdrawn ngo-profile) amount),
      total-received: (+ (get total-received ngo-profile) amount)
    }))
    
    (map-set withdrawal-history
      { ngo: tx-sender, withdrawal-id: (+ withdrawal-count u1) }
      { proposal-id: proposal-id, amount: amount, timestamp: burn-block-height }
    )
    
    (map-set ngo-withdrawal-count tx-sender (+ withdrawal-count u1))
    
    (var-set total-funds-disbursed (+ (var-get total-funds-disbursed) amount))
    (ok true)
  )
)

;; Administrative functions
(define-public (add-verifier (verifier principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (map-set verifiers verifier true))
  )
)

(define-public (remove-verifier (verifier principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (map-set verifiers verifier false))
  )
)

(define-public (toggle-contract-pause)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (var-set contract-paused (not (var-get contract-paused))))
  )
)

(define-public (complete-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (is-eq (get status proposal) u3) err-invalid-status)
    (asserts! (is-eq (get verified-milestones proposal) (get milestone-count proposal)) err-milestone-not-completed)
    
    (ok (map-set proposals proposal-id (merge proposal { status: u4 })))
  )
)

(define-public (cancel-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    
    (ok (map-set proposals proposal-id (merge proposal { status: u5 })))
  )
)

;; title: grant-disbursement
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

