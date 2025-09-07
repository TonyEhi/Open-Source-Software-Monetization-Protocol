;; Open Source Software Monetization Protocol
;; A smart contract for monetizing open source software projects

;; Error Constants
(define-constant ERR_NOT_AUTHORIZED (err u401))
(define-constant ERR_PROJECT_NOT_FOUND (err u404))
(define-constant ERR_INVALID_AMOUNT (err u400))
(define-constant ERR_INSUFFICIENT_BALANCE (err u402))
(define-constant ERR_PROJECT_ALREADY_EXISTS (err u409))
(define-constant ERR_INVALID_PERCENTAGE (err u403))
(define-constant ERR_LIST_FULL (err u500))
(define-constant ERR_MILESTONE_NOT_FOUND (err u405))
(define-constant ERR_BENEFIT_NOT_FOUND (err u406))

;; Contract Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant PROTOCOL_FEE_PERCENTAGE u2) ;; 2% protocol fee
(define-constant MAX_PROJECTS_PER_USER u50)

;; Data Variables
(define-data-var total-projects uint u0)
(define-data-var protocol-treasury uint u0)
(define-data-var timestamp-counter uint u0)

;; Data Maps
(define-map projects
  { project-id: uint }
  {
    owner: principal,
    name: (string-ascii 64),
    description: (string-ascii 256),
    repository-url: (string-ascii 128),
    license: (string-ascii 32),
    total-raised: uint,
    is-active: bool,
    created-at: uint
  }
)

(define-map project-contributors
  { project-id: uint, contributor: principal }
  {
    total-contribution: uint,
    last-contribution: uint,
    contribution-count: uint
  }
)

(define-map user-projects
  { owner: principal }
  { project-count: uint }
)

(define-map user-project-list
  { owner: principal, index: uint }
  { project-id: uint }
)

(define-map project-milestones
  { project-id: uint, milestone-id: uint }
  {
    title: (string-ascii 64),
    description: (string-ascii 256),
    target-amount: uint,
    current-amount: uint,
    is-completed: bool,
    created-at: uint
  }
)

(define-map project-benefits
  { project-id: uint, benefit-tier: uint }
  {
    title: (string-ascii 64),
    description: (string-ascii 256),
    minimum-contribution: uint,
    is-active: bool
  }
)

;; Private Functions
(define-private (get-protocol-fee (amount uint))
  (/ (* amount PROTOCOL_FEE_PERCENTAGE) u100)
)

(define-private (get-project-amount (amount uint))
  (- amount (get-protocol-fee amount))
)

(define-private (increment-timestamp)
  (let ((current-time (var-get timestamp-counter)))
    (var-set timestamp-counter (+ current-time u1))
    (+ current-time u1)
  )
)

(define-private (add-project-to-user (owner principal) (project-id uint))
  (let ((current-count (default-to u0 (get project-count (map-get? user-projects { owner: owner })))))
    (if (< current-count MAX_PROJECTS_PER_USER)
      (begin
        (map-set user-project-list
          { owner: owner, index: current-count }
          { project-id: project-id }
        )
        (map-set user-projects
          { owner: owner }
          { project-count: (+ current-count u1) }
        )
        (ok true)
      )
      ERR_LIST_FULL
    )
  )
)

;; Public Functions

;; Register a new open source project
(define-public (register-project 
  (name (string-ascii 64))
  (description (string-ascii 256))
  (repository-url (string-ascii 128))
  (license (string-ascii 32)))
  (let ((project-id (+ (var-get total-projects) u1)))
    (asserts! (is-none (map-get? projects { project-id: project-id })) ERR_PROJECT_ALREADY_EXISTS)
    
    ;; Create the project
    (map-set projects
      { project-id: project-id }
      {
        owner: tx-sender,
        name: name,
        description: description,
        repository-url: repository-url,
        license: license,
        total-raised: u0,
        is-active: true,
        created-at: (increment-timestamp)
      }
    )
    
    ;; Add to user's project list - fixed the issue here
    (try! (add-project-to-user tx-sender project-id))
    (var-set total-projects project-id)
    (ok project-id)
  )
)

;; Make a contribution to a project
(define-public (contribute-to-project (project-id uint) (amount uint))
  (let (
    (project (unwrap! (map-get? projects { project-id: project-id }) ERR_PROJECT_NOT_FOUND))
    (protocol-fee (get-protocol-fee amount))
    (project-amount (get-project-amount amount))
    (current-contribution (default-to 
      { total-contribution: u0, last-contribution: u0, contribution-count: u0 }
      (map-get? project-contributors { project-id: project-id, contributor: tx-sender })
    ))
  )
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (get is-active project) ERR_PROJECT_NOT_FOUND)
    
    ;; Transfer STX from contributor to project owner
    (try! (stx-transfer? project-amount tx-sender (get owner project)))
    
    ;; Transfer protocol fee to contract (if fee > 0)
    (if (> protocol-fee u0)
      (try! (stx-transfer? protocol-fee tx-sender (as-contract tx-sender)))
      true
    )
    
    ;; Update protocol treasury
    (var-set protocol-treasury (+ (var-get protocol-treasury) protocol-fee))
    
    ;; Update project total
    (map-set projects
      { project-id: project-id }
      (merge project { total-raised: (+ (get total-raised project) project-amount) })
    )
    
    ;; Update contributor stats
    (map-set project-contributors
      { project-id: project-id, contributor: tx-sender }
      {
        total-contribution: (+ (get total-contribution current-contribution) project-amount),
        last-contribution: project-amount,
        contribution-count: (+ (get contribution-count current-contribution) u1)
      }
    )
    
    (ok project-amount)
  )
)

;; Create a milestone for a project
(define-public (create-milestone 
  (project-id uint)
  (milestone-id uint)
  (title (string-ascii 64))
  (description (string-ascii 256))
  (target-amount uint))
  (let ((project (unwrap! (map-get? projects { project-id: project-id }) ERR_PROJECT_NOT_FOUND)))
    (asserts! (is-eq tx-sender (get owner project)) ERR_NOT_AUTHORIZED)
    (asserts! (> target-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (is-none (map-get? project-milestones { project-id: project-id, milestone-id: milestone-id })) ERR_PROJECT_ALREADY_EXISTS)
    
    (map-set project-milestones
      { project-id: project-id, milestone-id: milestone-id }
      {
        title: title,
        description: description,
        target-amount: target-amount,
        current-amount: u0,
        is-completed: false,
        created-at: (increment-timestamp)
      }
    )
    
    (ok true)
  )
)

;; Update milestone progress
(define-public (update-milestone-progress 
  (project-id uint)
  (milestone-id uint)
  (current-amount uint))
  (let (
    (project (unwrap! (map-get? projects { project-id: project-id }) ERR_PROJECT_NOT_FOUND))
    (milestone (unwrap! (map-get? project-milestones { project-id: project-id, milestone-id: milestone-id }) ERR_MILESTONE_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender (get owner project)) ERR_NOT_AUTHORIZED)
    
    (map-set project-milestones
      { project-id: project-id, milestone-id: milestone-id }
      (merge milestone { 
        current-amount: current-amount,
        is-completed: (>= current-amount (get target-amount milestone))
      })
    )
    
    (ok true)
  )
)

;; Add benefit tier for a project
(define-public (add-benefit-tier
  (project-id uint)
  (benefit-tier uint)
  (title (string-ascii 64))
  (description (string-ascii 256))
  (minimum-contribution uint))
  (let ((project (unwrap! (map-get? projects { project-id: project-id }) ERR_PROJECT_NOT_FOUND)))
    (asserts! (is-eq tx-sender (get owner project)) ERR_NOT_AUTHORIZED)
    (asserts! (> minimum-contribution u0) ERR_INVALID_AMOUNT)
    (asserts! (is-none (map-get? project-benefits { project-id: project-id, benefit-tier: benefit-tier })) ERR_PROJECT_ALREADY_EXISTS)
    
    (map-set project-benefits
      { project-id: project-id, benefit-tier: benefit-tier }
      {
        title: title,
        description: description,
        minimum-contribution: minimum-contribution,
        is-active: true
      }
    )
    
    (ok true)
  )
)

;; Update project status (activate/deactivate)
(define-public (update-project-status (project-id uint) (is-active bool))
  (let ((project (unwrap! (map-get? projects { project-id: project-id }) ERR_PROJECT_NOT_FOUND)))
    (asserts! (is-eq tx-sender (get owner project)) ERR_NOT_AUTHORIZED)
    
    (map-set projects
      { project-id: project-id }
      (merge project { is-active: is-active })
    )
    
    (ok true)
  )
)

;; Update benefit tier status
(define-public (update-benefit-tier-status 
  (project-id uint) 
  (benefit-tier uint) 
  (is-active bool))
  (let (
    (project (unwrap! (map-get? projects { project-id: project-id }) ERR_PROJECT_NOT_FOUND))
    (benefit (unwrap! (map-get? project-benefits { project-id: project-id, benefit-tier: benefit-tier }) ERR_BENEFIT_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender (get owner project)) ERR_NOT_AUTHORIZED)
    
    (map-set project-benefits
      { project-id: project-id, benefit-tier: benefit-tier }
      (merge benefit { is-active: is-active })
    )
    
    (ok true)
  )
)

;; Withdraw protocol fees (only contract owner)
(define-public (withdraw-protocol-fees (amount uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (<= amount (var-get protocol-treasury)) ERR_INSUFFICIENT_BALANCE)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    (try! (as-contract (stx-transfer? amount tx-sender CONTRACT_OWNER)))
    (var-set protocol-treasury (- (var-get protocol-treasury) amount))
    
    (ok amount)
  )
)

;; Emergency pause all contributions (only contract owner)
(define-public (emergency-pause)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    ;; Implementation would set a pause flag
    (ok true)
  )
)

;; Read-only Functions

;; Get project details
(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id })
)

;; Get contributor stats for a project
(define-read-only (get-contributor-stats (project-id uint) (contributor principal))
  (map-get? project-contributors { project-id: project-id, contributor: contributor })
)

;; Get user's project count
(define-read-only (get-user-project-count (owner principal))
  (default-to u0 (get project-count (map-get? user-projects { owner: owner })))
)

;; Get specific project from user's list
(define-read-only (get-user-project-at-index (owner principal) (index uint))
  (map-get? user-project-list { owner: owner, index: index })
)

;; Get milestone details
(define-read-only (get-milestone (project-id uint) (milestone-id uint))
  (map-get? project-milestones { project-id: project-id, milestone-id: milestone-id })
)

;; Get benefit tier details
(define-read-only (get-benefit-tier (project-id uint) (benefit-tier uint))
  (map-get? project-benefits { project-id: project-id, benefit-tier: benefit-tier })
)

;; Get total number of projects
(define-read-only (get-total-projects)
  (var-get total-projects)
)

;; Get protocol treasury balance
(define-read-only (get-protocol-treasury)
  (var-get protocol-treasury)
)

;; Get contract owner
(define-read-only (get-contract-owner)
  CONTRACT_OWNER
)

;; Get current timestamp counter
(define-read-only (get-current-timestamp)
  (var-get timestamp-counter)
)

;; Calculate protocol fee for an amount
(define-read-only (calculate-protocol-fee (amount uint))
  (get-protocol-fee amount)
)

;; Calculate project amount after fee
(define-read-only (calculate-project-amount (amount uint))
  (get-project-amount amount)
)

;; Check if user qualifies for benefit tier
(define-read-only (qualifies-for-benefit (project-id uint) (benefit-tier uint) (contributor principal))
  (match (map-get? project-benefits { project-id: project-id, benefit-tier: benefit-tier })
    benefit (match (map-get? project-contributors { project-id: project-id, contributor: contributor })
      contribution (and 
        (get is-active benefit)
        (>= (get total-contribution contribution) (get minimum-contribution benefit))
      )
      false
    )
    false
  )
)

;; Get project statistics
(define-read-only (get-project-stats (project-id uint))
  (match (map-get? projects { project-id: project-id })
    project (ok {
      total-raised: (get total-raised project),
      is-active: (get is-active project),
      created-at: (get created-at project),
      owner: (get owner project)
    })
    ERR_PROJECT_NOT_FOUND
  )
)

;; Check if project exists and is active
(define-read-only (is-project-active (project-id uint))
  (match (map-get? projects { project-id: project-id })
    project (get is-active project)
    false
  )
)

;; Check if milestone is completed
(define-read-only (is-milestone-completed (project-id uint) (milestone-id uint))
  (match (map-get? project-milestones { project-id: project-id, milestone-id: milestone-id })
    milestone (get is-completed milestone)
    false
  )
)

;; Get total contributions by a user across all projects
(define-read-only (get-total-user-contributions (contributor principal))
  (let ((project-count (get-user-project-count contributor)))
    ;; This is a simplified version - in a real implementation, 
    ;; you'd iterate through all projects to sum contributions
    u0
  )
)