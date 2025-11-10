;; Broadband Cooperative Manager Contract
;; Manages member subscriptions, network buildout, bandwidth allocation, maintenance, and governance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-member (err u103))
(define-constant err-not-member (err u104))
(define-constant err-invalid-tier (err u105))
(define-constant err-payment-failed (err u106))
(define-constant err-proposal-expired (err u107))
(define-constant err-already-voted (err u108))
(define-constant err-invalid-status (err u109))
(define-constant err-insufficient-votes (err u110))

;; Data Variables
(define-data-var member-id-nonce uint u0)
(define-data-var node-id-nonce uint u0)
(define-data-var task-id-nonce uint u0)
(define-data-var proposal-id-nonce uint u0)
(define-data-var total-members uint u0)

;; Subscription Tiers
(define-constant tier-basic u1)    ;; 100 Mbps
(define-constant tier-standard u2) ;; 500 Mbps
(define-constant tier-premium u3)  ;; 1 Gbps
(define-constant tier-ultimate u4) ;; 10 Gbps

;; Member Status
(define-constant status-active u1)
(define-constant status-suspended u2)
(define-constant status-inactive u3)

;; Node Status
(define-constant node-online u1)
(define-constant node-offline u2)
(define-constant node-maintenance u3)

;; Task Status
(define-constant task-pending u1)
(define-constant task-assigned u2)
(define-constant task-in-progress u3)
(define-constant task-completed u4)

;; Proposal Status
(define-constant proposal-active u1)
(define-constant proposal-passed u2)
(define-constant proposal-rejected u3)
(define-constant proposal-executed u4)

;; Data Maps

;; Member Registry
(define-map members
    { member-id: uint }
    {
        principal: principal,
        subscription-tier: uint,
        join-date: uint,
        last-payment: uint,
        status: uint,
        voting-power: uint
    }
)

;; Member Lookup by Principal
(define-map member-principals
    { principal: principal }
    { member-id: uint }
)

;; Network Infrastructure Nodes
(define-map network-nodes
    { node-id: uint }
    {
        location: (string-ascii 256),
        equipment-type: (string-ascii 128),
        installation-date: uint,
        status: uint,
        responsible-member: (optional uint)
    }
)

;; Bandwidth Allocations
(define-map bandwidth-allocations
    { member-id: uint }
    {
        allocated-speed: uint,
        data-cap: uint,
        priority-level: uint,
        usage-current-month: uint
    }
)

;; Maintenance Tasks
(define-map maintenance-tasks
    { task-id: uint }
    {
        reporter: uint,
        description: (string-ascii 512),
        priority: uint,
        assigned-to: (optional principal),
        status: uint,
        reported-at: uint,
        resolved-at: (optional uint)
    }
)

;; Governance Proposals
(define-map proposals
    { proposal-id: uint }
    {
        title: (string-ascii 256),
        description: (string-ascii 512),
        proposer: uint,
        created-at: uint,
        voting-deadline: uint,
        votes-for: uint,
        votes-against: uint,
        status: uint
    }
)

;; Vote Records
(define-map votes
    { proposal-id: uint, member-id: uint }
    { vote: bool }
)

;; Payment History
(define-map payments
    { member-id: uint, payment-id: uint }
    {
        amount: uint,
        payment-date: uint,
        period: uint
    }
)

;; Read-only Functions

(define-read-only (get-member (member-id uint))
    (map-get? members { member-id: member-id })
)

(define-read-only (get-member-by-principal (principal principal))
    (match (map-get? member-principals { principal: principal })
        member-data (get-member (get member-id member-data))
        none
    )
)

(define-read-only (get-network-node (node-id uint))
    (map-get? network-nodes { node-id: node-id })
)

(define-read-only (get-bandwidth-allocation (member-id uint))
    (map-get? bandwidth-allocations { member-id: member-id })
)

(define-read-only (get-maintenance-task (task-id uint))
    (map-get? maintenance-tasks { task-id: task-id })
)

(define-read-only (get-proposal (proposal-id uint))
    (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-vote (proposal-id uint) (member-id uint))
    (map-get? votes { proposal-id: proposal-id, member-id: member-id })
)

(define-read-only (get-total-members)
    (ok (var-get total-members))
)

(define-read-only (is-member (principal principal))
    (is-some (map-get? member-principals { principal: principal }))
)

;; Public Functions

;; Register New Member
(define-public (register-member (subscription-tier uint))
    (let
        (
            (member-id (var-get member-id-nonce))
        )
        (asserts! (not (is-member tx-sender)) err-already-member)
        (asserts!
            (or
                (is-eq subscription-tier tier-basic)
                (is-eq subscription-tier tier-standard)
                (is-eq subscription-tier tier-premium)
                (is-eq subscription-tier tier-ultimate)
            )
            err-invalid-tier
        )
        
        (map-set members
            { member-id: member-id }
            {
                principal: tx-sender,
                subscription-tier: subscription-tier,
                join-date: block-height,
                last-payment: block-height,
                status: status-active,
                voting-power: u1
            }
        )
        
        (map-set member-principals
            { principal: tx-sender }
            { member-id: member-id }
        )
        
        (var-set member-id-nonce (+ member-id u1))
        (var-set total-members (+ (var-get total-members) u1))
        
        ;; Set initial bandwidth allocation
        (allocate-bandwidth-internal member-id subscription-tier)
        
        (ok member-id)
    )
)

;; Update Subscription Tier
(define-public (update-subscription (new-tier uint))
    (let
        (
            (member-lookup (unwrap! (map-get? member-principals { principal: tx-sender }) err-not-member))
            (member-id (get member-id member-lookup))
            (member-data (unwrap! (get-member member-id) err-not-found))
        )
        (asserts!
            (or
                (is-eq new-tier tier-basic)
                (is-eq new-tier tier-standard)
                (is-eq new-tier tier-premium)
                (is-eq new-tier tier-ultimate)
            )
            err-invalid-tier
        )
        
        (map-set members
            { member-id: member-id }
            (merge member-data { subscription-tier: new-tier })
        )
        
        (allocate-bandwidth-internal member-id new-tier)
        (ok true)
    )
)

;; Process Payment
(define-public (process-payment (member-id uint) (amount uint))
    (let
        (
            (member-data (unwrap! (get-member member-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get principal member-data)) err-unauthorized)
        
        (map-set members
            { member-id: member-id }
            (merge member-data { last-payment: block-height })
        )
        
        (ok true)
    )
)

;; Add Network Node
(define-public (add-network-node
    (location (string-ascii 256))
    (equipment-type (string-ascii 128))
    (responsible-member-id (optional uint)))
    (let
        (
            (node-id (var-get node-id-nonce))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set network-nodes
            { node-id: node-id }
            {
                location: location,
                equipment-type: equipment-type,
                installation-date: block-height,
                status: node-online,
                responsible-member: responsible-member-id
            }
        )
        
        (var-set node-id-nonce (+ node-id u1))
        (ok node-id)
    )
)

;; Update Node Status
(define-public (update-node-status (node-id uint) (new-status uint))
    (let
        (
            (node-data (unwrap! (get-network-node node-id) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set network-nodes
            { node-id: node-id }
            (merge node-data { status: new-status })
        )
        (ok true)
    )
)

;; Internal Bandwidth Allocation
(define-private (allocate-bandwidth-internal (member-id uint) (tier uint))
    (let
        (
            (speed (if (is-eq tier tier-basic) u100
                    (if (is-eq tier tier-standard) u500
                    (if (is-eq tier tier-premium) u1000 u10000))))
            (data-cap (if (is-eq tier tier-basic) u1000
                      (if (is-eq tier tier-standard) u5000
                      (if (is-eq tier tier-premium) u10000 u100000))))
            (priority (if (is-eq tier tier-ultimate) u3
                      (if (is-eq tier tier-premium) u2 u1)))
        )
        (map-set bandwidth-allocations
            { member-id: member-id }
            {
                allocated-speed: speed,
                data-cap: data-cap,
                priority-level: priority,
                usage-current-month: u0
            }
        )
        true
    )
)

;; Report Maintenance Issue
(define-public (report-issue (description (string-ascii 512)) (priority uint))
    (let
        (
            (task-id (var-get task-id-nonce))
            (member-lookup (unwrap! (map-get? member-principals { principal: tx-sender }) err-not-member))
            (member-id (get member-id member-lookup))
        )
        (map-set maintenance-tasks
            { task-id: task-id }
            {
                reporter: member-id,
                description: description,
                priority: priority,
                assigned-to: none,
                status: task-pending,
                reported-at: block-height,
                resolved-at: none
            }
        )
        
        (var-set task-id-nonce (+ task-id u1))
        (ok task-id)
    )
)

;; Assign Maintenance Task
(define-public (assign-maintenance (task-id uint) (technician principal))
    (let
        (
            (task-data (unwrap! (get-maintenance-task task-id) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set maintenance-tasks
            { task-id: task-id }
            (merge task-data {
                assigned-to: (some technician),
                status: task-assigned
            })
        )
        (ok true)
    )
)

;; Complete Maintenance Task
(define-public (complete-maintenance (task-id uint))
    (let
        (
            (task-data (unwrap! (get-maintenance-task task-id) err-not-found))
        )
        (asserts!
            (or
                (is-eq tx-sender contract-owner)
                (is-eq (some tx-sender) (get assigned-to task-data))
            )
            err-unauthorized
        )
        
        (map-set maintenance-tasks
            { task-id: task-id }
            (merge task-data {
                status: task-completed,
                resolved-at: (some block-height)
            })
        )
        (ok true)
    )
)

;; Submit Governance Proposal
(define-public (submit-proposal
    (title (string-ascii 256))
    (description (string-ascii 512))
    (voting-duration uint))
    (let
        (
            (proposal-id (var-get proposal-id-nonce))
            (member-lookup (unwrap! (map-get? member-principals { principal: tx-sender }) err-not-member))
            (member-id (get member-id member-lookup))
        )
        (map-set proposals
            { proposal-id: proposal-id }
            {
                title: title,
                description: description,
                proposer: member-id,
                created-at: block-height,
                voting-deadline: (+ block-height voting-duration),
                votes-for: u0,
                votes-against: u0,
                status: proposal-active
            }
        )
        
        (var-set proposal-id-nonce (+ proposal-id u1))
        (ok proposal-id)
    )
)

;; Cast Vote on Proposal
(define-public (cast-vote (proposal-id uint) (vote-for bool))
    (let
        (
            (member-lookup (unwrap! (map-get? member-principals { principal: tx-sender }) err-not-member))
            (member-id (get member-id member-lookup))
            (proposal-data (unwrap! (get-proposal proposal-id) err-not-found))
        )
        (asserts! (is-eq (get status proposal-data) proposal-active) err-invalid-status)
        (asserts! (<= block-height (get voting-deadline proposal-data)) err-proposal-expired)
        (asserts! (is-none (get-vote proposal-id member-id)) err-already-voted)
        
        (map-set votes
            { proposal-id: proposal-id, member-id: member-id }
            { vote: vote-for }
        )
        
        (map-set proposals
            { proposal-id: proposal-id }
            (merge proposal-data {
                votes-for: (if vote-for (+ (get votes-for proposal-data) u1) (get votes-for proposal-data)),
                votes-against: (if vote-for (get votes-against proposal-data) (+ (get votes-against proposal-data) u1))
            })
        )
        
        (ok true)
    )
)

;; Finalize Proposal
(define-public (finalize-proposal (proposal-id uint))
    (let
        (
            (proposal-data (unwrap! (get-proposal proposal-id) err-not-found))
            (total-votes (+ (get votes-for proposal-data) (get votes-against proposal-data)))
            (passed (> (get votes-for proposal-data) (get votes-against proposal-data)))
        )
        (asserts! (is-eq (get status proposal-data) proposal-active) err-invalid-status)
        (asserts! (> block-height (get voting-deadline proposal-data)) err-invalid-status)
        
        (map-set proposals
            { proposal-id: proposal-id }
            (merge proposal-data {
                status: (if passed proposal-passed proposal-rejected)
            })
        )
        (ok passed)
    )
)

