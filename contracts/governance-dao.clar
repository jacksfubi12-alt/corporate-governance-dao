;; Corporate Governance DAO Smart Contract
;; A transparent system for board decision-making with token-weighted voting

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-PROPOSAL (err u101))
(define-constant ERR-ALREADY-VOTED (err u102))
(define-constant ERR-VOTING-CLOSED (err u103))
(define-constant ERR-INSUFFICIENT-TOKENS (err u104))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u105))
(define-constant ERR-VOTING-ACTIVE (err u106))
(define-constant ERR-QUORUM-NOT-MET (err u107))
(define-constant ERR-INVALID-AMOUNT (err u108))
(define-constant ERR-TRANSFER-FAILED (err u109))
(define-constant ERR-ALREADY-INITIALIZED (err u110))
(define-constant ERR-NOT-INITIALIZED (err u111))
(define-constant ERR-INVALID-PARAMETERS (err u112))

;; Token configuration
(define-constant TOKEN-NAME "Corporate Governance Token")
(define-constant TOKEN-SYMBOL "CGT")
(define-constant TOKEN-DECIMALS u6)
(define-constant MICRO-UNITS u1000000)

;; Governance parameters
(define-constant MIN-PROPOSAL-TOKENS u1000000000) ;; 1000 tokens
(define-constant VOTING-PERIOD u10080) ;; ~7 days in blocks
(define-constant APPROVAL-THRESHOLD u51) ;; 51%

;; Data Variables
(define-data-var contract-initialized bool false)
(define-data-var total-token-supply uint u0)
(define-data-var proposal-counter uint u0)
(define-data-var quorum-percentage uint u20) ;; 20% default
(define-data-var contract-paused bool false)

;; Token balances
(define-map token-balances principal uint)

;; Proposal categories
(define-constant CATEGORY-BUDGET u1)
(define-constant CATEGORY-POLICY u2)
(define-constant CATEGORY-STRATEGIC u3)
(define-constant CATEGORY-APPOINTMENT u4)
(define-constant CATEGORY-DIVIDEND u5)

;; Proposal structure
(define-map proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-utf8 500),
    category: uint,
    created-at: uint,
    voting-ends-at: uint,
    votes-for: uint,
    votes-against: uint,
    total-votes-cast: uint,
    status: (string-ascii 20),
    executed: bool
  }
)

;; Vote records
(define-map votes
  { proposal-id: uint, voter: principal }
  {
    vote-weight: uint,
    vote-for: bool,
    voted-at: uint
  }
)

;; Proposal metadata
(define-map proposal-metadata
  uint
  {
    documentation-uri: (string-utf8 200),
    financial-impact: uint,
    requires-execution: bool
  }
)

;; Helper Functions

(define-read-only (get-token-balance (account principal))
  (default-to u0 (map-get? token-balances account))
)

(define-read-only (get-total-supply)
  (var-get total-token-supply)
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-proposal-count)
  (var-get proposal-counter)
)

(define-read-only (get-quorum-requirement)
  (/ (* (var-get total-token-supply) (var-get quorum-percentage)) u100)
)

(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

(define-read-only (get-voting-power (account principal))
  (get-token-balance account)
)

(define-read-only (has-voted (proposal-id uint) (voter principal))
  (is-some (get-vote proposal-id voter))
)

(define-read-only (get-proposal-status (proposal-id uint))
  (match (get-proposal proposal-id)
    proposal (ok (get status proposal))
    ERR-PROPOSAL-NOT-FOUND
  )
)

(define-read-only (calculate-vote-result (proposal-id uint))
  (match (get-proposal proposal-id)
    proposal
      (let
        (
          (votes-for (get votes-for proposal))
          (votes-against (get votes-against proposal))
          (total-votes (get total-votes-cast proposal))
          (quorum (get-quorum-requirement))
          (approval-votes-needed (/ (* total-votes APPROVAL-THRESHOLD) u100))
        )
        (ok {
          votes-for: votes-for,
          votes-against: votes-against,
          total-votes: total-votes,
          quorum-met: (>= total-votes quorum),
          approved: (and (>= total-votes quorum) (>= votes-for approval-votes-needed)),
          quorum-required: quorum
        })
      )
    ERR-PROPOSAL-NOT-FOUND
  )
)

(define-read-only (is-voting-active (proposal-id uint))
  (match (get-proposal proposal-id)
    proposal
      (let
        (
          (ends-at (get voting-ends-at proposal))
          (current-height stacks-block-height)
        )
        (ok (and (<= current-height ends-at) (is-eq (get status proposal) "active")))
      )
    ERR-PROPOSAL-NOT-FOUND
  )
)

(define-read-only (get-proposal-metadata (proposal-id uint))
  (map-get? proposal-metadata proposal-id)
)

;; Private Functions

(define-private (set-token-balance (account principal) (amount uint))
  (map-set token-balances account amount)
)

(define-private (is-valid-category (category uint))
  (and (>= category u1) (<= category u5))
)

;; Administrative Functions

(define-public (initialize (initial-supply uint))
  (begin
    (asserts! (not (var-get contract-initialized)) ERR-ALREADY-INITIALIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> initial-supply u0) ERR-INVALID-AMOUNT)
    
    (var-set contract-initialized true)
    (var-set total-token-supply initial-supply)
    (set-token-balance CONTRACT-OWNER initial-supply)
    
    (ok true)
  )
)

(define-public (mint-tokens (recipient principal) (amount uint))
  (begin
    (asserts! (var-get contract-initialized) ERR-NOT-INITIALIZED)
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    
    (let
      (
        (sender-balance (get-token-balance tx-sender))
        (recipient-balance (get-token-balance recipient))
      )
      (asserts! (>= sender-balance amount) ERR-INSUFFICIENT-TOKENS)
      
      (set-token-balance tx-sender (- sender-balance amount))
      (set-token-balance recipient (+ recipient-balance amount))
      
      (ok true)
    )
  )
)

(define-public (update-quorum (new-quorum uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (and (> new-quorum u0) (<= new-quorum u100)) ERR-INVALID-PARAMETERS)
    
    (var-set quorum-percentage new-quorum)
    (ok true)
  )
)

(define-public (toggle-pause)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    (var-set contract-paused (not (var-get contract-paused)))
    (ok (var-get contract-paused))
  )
)

;; Core Governance Functions

(define-public (create-proposal
  (title (string-ascii 100))
  (description (string-utf8 500))
  (category uint)
  (documentation-uri (string-utf8 200))
  (financial-impact uint)
)
  (let
    (
      (proposer-balance (get-token-balance tx-sender))
      (proposal-id (+ (var-get proposal-counter) u1))
      (current-height stacks-block-height)
      (voting-end-height (+ current-height VOTING-PERIOD))
    )
    (asserts! (var-get contract-initialized) ERR-NOT-INITIALIZED)
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (>= proposer-balance MIN-PROPOSAL-TOKENS) ERR-INSUFFICIENT-TOKENS)
    (asserts! (is-valid-category category) ERR-INVALID-PARAMETERS)
    (asserts! (> (len title) u0) ERR-INVALID-PARAMETERS)
    (asserts! (> (len description) u0) ERR-INVALID-PARAMETERS)
    
    (map-set proposals proposal-id
      {
        proposer: tx-sender,
        title: title,
        description: description,
        category: category,
        created-at: current-height,
        voting-ends-at: voting-end-height,
        votes-for: u0,
        votes-against: u0,
        total-votes-cast: u0,
        status: "active",
        executed: false
      }
    )
    
    (map-set proposal-metadata proposal-id
      {
        documentation-uri: documentation-uri,
        financial-impact: financial-impact,
        requires-execution: (> financial-impact u0)
      }
    )
    
    (var-set proposal-counter proposal-id)
    (ok proposal-id)
  )
)

(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let
    (
      (voter-balance (get-token-balance tx-sender))
      (proposal (unwrap! (get-proposal proposal-id) ERR-PROPOSAL-NOT-FOUND))
      (current-height stacks-block-height)
    )
    (asserts! (var-get contract-initialized) ERR-NOT-INITIALIZED)
    (asserts! (not (var-get contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (> voter-balance u0) ERR-INSUFFICIENT-TOKENS)
    (asserts! (not (has-voted proposal-id tx-sender)) ERR-ALREADY-VOTED)
    (asserts! (<= current-height (get voting-ends-at proposal)) ERR-VOTING-CLOSED)
    (asserts! (is-eq (get status proposal) "active") ERR-VOTING-CLOSED)
    
    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      {
        vote-weight: voter-balance,
        vote-for: vote-for,
        voted-at: current-height
      }
    )
    
    (map-set proposals proposal-id
      (merge proposal
        {
          votes-for: (if vote-for (+ (get votes-for proposal) voter-balance) (get votes-for proposal)),
          votes-against: (if vote-for (get votes-against proposal) (+ (get votes-against proposal) voter-balance)),
          total-votes-cast: (+ (get total-votes-cast proposal) voter-balance)
        }
      )
    )
    
    (ok true)
  )
)

(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (get-proposal proposal-id) ERR-PROPOSAL-NOT-FOUND))
      (current-height stacks-block-height)
      (vote-result (unwrap! (calculate-vote-result proposal-id) ERR-PROPOSAL-NOT-FOUND))
    )
    (asserts! (var-get contract-initialized) ERR-NOT-INITIALIZED)
    (asserts! (> current-height (get voting-ends-at proposal)) ERR-VOTING-ACTIVE)
    (asserts! (is-eq (get status proposal) "active") ERR-INVALID-PROPOSAL)
    
    (let
      (
        (quorum-met (get quorum-met vote-result))
        (approved (get approved vote-result))
        (new-status (if quorum-met
                      (if approved "approved" "rejected")
                      "quorum-failed"))
      )
      (map-set proposals proposal-id
        (merge proposal
          {
            status: new-status,
            executed: true
          }
        )
      )
      
      (ok new-status)
    )
  )
)

;; Extended Query Functions

(define-read-only (get-active-proposals)
  (ok (var-get proposal-counter))
)

(define-read-only (get-voter-participation (proposal-id uint) (voter principal))
  (match (get-vote proposal-id voter)
    vote-record
      (ok {
        has-voted: true,
        vote-for: (get vote-for vote-record),
        vote-weight: (get vote-weight vote-record),
        voted-at: (get voted-at vote-record)
      })
    (ok {
      has-voted: false,
      vote-for: false,
      vote-weight: u0,
      voted-at: u0
    })
  )
)

(define-read-only (get-proposal-details-extended (proposal-id uint))
  (match (get-proposal proposal-id)
    proposal
      (match (get-proposal-metadata proposal-id)
        metadata
          (ok {
            proposal: proposal,
            metadata: metadata,
            vote-result: (unwrap! (calculate-vote-result proposal-id) ERR-PROPOSAL-NOT-FOUND)
          })
        (ok {
          proposal: proposal,
          metadata: {
            documentation-uri: u"",
            financial-impact: u0,
            requires-execution: false
          },
          vote-result: (unwrap! (calculate-vote-result proposal-id) ERR-PROPOSAL-NOT-FOUND)
        })
      )
    ERR-PROPOSAL-NOT-FOUND
  )
)

;; title: governance-dao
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

