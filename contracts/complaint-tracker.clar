;; Public Complaint Resolution System
;; A transparent blockchain-based system for tracking and resolving public complaints

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-priority (err u105))
(define-constant err-invalid-category (err u106))
(define-constant err-complaint-closed (err u107))
(define-constant err-invalid-rating (err u108))
(define-constant err-empty-description (err u109))
(define-constant err-invalid-role (err u110))

;; Status constants
(define-constant status-filed u1)
(define-constant status-under-review u2)
(define-constant status-in-progress u3)
(define-constant status-resolved u4)
(define-constant status-closed u5)
(define-constant status-rejected u6)

;; Priority constants
(define-constant priority-low u1)
(define-constant priority-medium u2)
(define-constant priority-high u3)
(define-constant priority-critical u4)

;; Role constants
(define-constant role-citizen u1)
(define-constant role-reviewer u2)
(define-constant role-administrator u3)

;; Data Variables
(define-data-var complaint-id-nonce uint u0)
(define-data-var update-id-nonce uint u0)
(define-data-var total-complaints uint u0)
(define-data-var total-resolved uint u0)
(define-data-var total-closed uint u0)

;; Data Maps
(define-map complaints
  { complaint-id: uint }
  {
    complainant: principal,
    title: (string-ascii 100),
    description: (string-utf8 500),
    category: (string-ascii 50),
    priority: uint,
    status: uint,
    assigned-to: (optional principal),
    created-at: uint,
    updated-at: uint,
    resolved-at: (optional uint),
    satisfaction-rating: (optional uint)
  }
)

(define-map complaint-resolutions
  { complaint-id: uint }
  {
    resolution-notes: (string-utf8 500),
    resolved-by: principal,
    resolution-timestamp: uint,
    actions-taken: (string-utf8 500),
    follow-up-required: bool
  }
)

(define-map complaint-updates
  { update-id: uint }
  {
    complaint-id: uint,
    previous-status: uint,
    new-status: uint,
    updated-by: principal,
    update-notes: (string-utf8 300),
    timestamp: uint
  }
)

(define-map user-roles
  { user: principal }
  { role: uint }
)

(define-map user-complaint-count
  { user: principal }
  { count: uint }
)

(define-map category-complaints
  { category: (string-ascii 50) }
  { count: uint }
)

(define-map assigned-complaints
  { assignee: principal }
  { active-count: uint }
)

;; Initialize contract owner as administrator
(map-set user-roles { user: contract-owner } { role: role-administrator })

;; Private Functions
(define-private (is-valid-status (status uint))
  (or
    (is-eq status status-filed)
    (is-eq status status-under-review)
    (is-eq status status-in-progress)
    (is-eq status status-resolved)
    (is-eq status status-closed)
    (is-eq status status-rejected)
  )
)

(define-private (is-valid-priority (priority uint))
  (or
    (is-eq priority priority-low)
    (is-eq priority priority-medium)
    (is-eq priority priority-high)
    (is-eq priority priority-critical)
  )
)

(define-private (is-valid-rating (rating uint))
  (and (>= rating u1) (<= rating u5))
)

(define-private (increment-category-count (category (string-ascii 50)))
  (let
    (
      (current-count (default-to u0 (get count (map-get? category-complaints { category: category }))))
    )
    (map-set category-complaints { category: category } { count: (+ current-count u1) })
  )
)

(define-private (increment-user-complaint-count (user principal))
  (let
    (
      (current-count (default-to u0 (get count (map-get? user-complaint-count { user: user }))))
    )
    (map-set user-complaint-count { user: user } { count: (+ current-count u1) })
  )
)

(define-private (update-assigned-count (assignee principal) (increment bool))
  (let
    (
      (current-count (default-to u0 (get active-count (map-get? assigned-complaints { assignee: assignee }))))
    )
    (if increment
      (map-set assigned-complaints { assignee: assignee } { active-count: (+ current-count u1) })
      (map-set assigned-complaints { assignee: assignee } { active-count: (- current-count u1) })
    )
  )
)

;; Read-only Functions
(define-read-only (get-complaint (complaint-id uint))
  (map-get? complaints { complaint-id: complaint-id })
)

(define-read-only (get-complaint-resolution (complaint-id uint))
  (map-get? complaint-resolutions { complaint-id: complaint-id })
)

(define-read-only (get-complaint-update (update-id uint))
  (map-get? complaint-updates { update-id: update-id })
)

(define-read-only (get-user-role (user principal))
  (default-to role-citizen (get role (map-get? user-roles { user: user })))
)

(define-read-only (get-user-complaint-count-value (user principal))
  (default-to u0 (get count (map-get? user-complaint-count { user: user })))
)

(define-read-only (get-category-count (category (string-ascii 50)))
  (default-to u0 (get count (map-get? category-complaints { category: category })))
)

(define-read-only (get-assigned-count (assignee principal))
  (default-to u0 (get active-count (map-get? assigned-complaints { assignee: assignee })))
)

(define-read-only (get-total-complaints)
  (var-get total-complaints)
)

(define-read-only (get-total-resolved)
  (var-get total-resolved)
)

(define-read-only (get-total-closed)
  (var-get total-closed)
)

(define-read-only (get-current-complaint-id)
  (var-get complaint-id-nonce)
)

(define-read-only (is-administrator (user principal))
  (is-eq (get-user-role user) role-administrator)
)

(define-read-only (is-reviewer (user principal))
  (or 
    (is-eq (get-user-role user) role-reviewer)
    (is-eq (get-user-role user) role-administrator)
  )
)

(define-read-only (can-modify-complaint (complaint-id uint) (user principal))
  (match (get-complaint complaint-id)
    complaint
      (or
        (is-eq (get complainant complaint) user)
        (is-reviewer user)
      )
    false
  )
)

;; Public Functions
(define-public (file-complaint (title (string-ascii 100)) (description (string-utf8 500)) (category (string-ascii 50)) (priority uint))
  (let
    (
      (new-complaint-id (+ (var-get complaint-id-nonce) u1))
      (current-block stacks-block-height)
    )
    (asserts! (> (len description) u0) err-empty-description)
    (asserts! (is-valid-priority priority) err-invalid-priority)
    
    (map-set complaints
      { complaint-id: new-complaint-id }
      {
        complainant: tx-sender,
        title: title,
        description: description,
        category: category,
        priority: priority,
        status: status-filed,
        assigned-to: none,
        created-at: current-block,
        updated-at: current-block,
        resolved-at: none,
        satisfaction-rating: none
      }
    )
    
    (var-set complaint-id-nonce new-complaint-id)
    (var-set total-complaints (+ (var-get total-complaints) u1))
    (increment-category-count category)
    (increment-user-complaint-count tx-sender)
    
    (ok new-complaint-id)
  )
)

(define-public (update-complaint-status (complaint-id uint) (new-status uint) (update-notes (string-utf8 300)))
  (let
    (
      (complaint (unwrap! (get-complaint complaint-id) err-not-found))
      (current-status (get status complaint))
      (new-update-id (+ (var-get update-id-nonce) u1))
      (current-block stacks-block-height)
    )
    (asserts! (is-reviewer tx-sender) err-unauthorized)
    (asserts! (is-valid-status new-status) err-invalid-status)
    (asserts! (not (is-eq current-status status-closed)) err-complaint-closed)
    
    (map-set complaints
      { complaint-id: complaint-id }
      (merge complaint {
        status: new-status,
        updated-at: current-block
      })
    )
    
    (map-set complaint-updates
      { update-id: new-update-id }
      {
        complaint-id: complaint-id,
        previous-status: current-status,
        new-status: new-status,
        updated-by: tx-sender,
        update-notes: update-notes,
        timestamp: current-block
      }
    )
    
    (var-set update-id-nonce new-update-id)
    
    (if (is-eq new-status status-resolved)
      (var-set total-resolved (+ (var-get total-resolved) u1))
      true
    )
    
    (if (is-eq new-status status-closed)
      (var-set total-closed (+ (var-get total-closed) u1))
      true
    )
    
    (ok true)
  )
)

(define-public (assign-complaint (complaint-id uint) (assignee principal))
  (let
    (
      (complaint (unwrap! (get-complaint complaint-id) err-not-found))
      (current-assignee (get assigned-to complaint))
      (current-block stacks-block-height)
    )
    (asserts! (is-reviewer tx-sender) err-unauthorized)
    (asserts! (not (is-eq (get status complaint) status-closed)) err-complaint-closed)
    
    (match current-assignee
      previous-assignee (update-assigned-count previous-assignee false)
      true
    )
    
    (update-assigned-count assignee true)
    
    (map-set complaints
      { complaint-id: complaint-id }
      (merge complaint {
        assigned-to: (some assignee),
        updated-at: current-block
      })
    )
    
    (ok true)
  )
)

(define-public (resolve-complaint (complaint-id uint) (resolution-notes (string-utf8 500)) (actions-taken (string-utf8 500)) (follow-up-required bool))
  (let
    (
      (complaint (unwrap! (get-complaint complaint-id) err-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (is-reviewer tx-sender) err-unauthorized)
    (asserts! (not (is-eq (get status complaint) status-closed)) err-complaint-closed)
    
    (map-set complaint-resolutions
      { complaint-id: complaint-id }
      {
        resolution-notes: resolution-notes,
        resolved-by: tx-sender,
        resolution-timestamp: current-block,
        actions-taken: actions-taken,
        follow-up-required: follow-up-required
      }
    )
    
    (map-set complaints
      { complaint-id: complaint-id }
      (merge complaint {
        status: status-resolved,
        resolved-at: (some current-block),
        updated-at: current-block
      })
    )
    
    (var-set total-resolved (+ (var-get total-resolved) u1))
    
    (match (get assigned-to complaint)
      assignee (update-assigned-count assignee false)
      true
    )
    
    (ok true)
  )
)

(define-public (close-complaint (complaint-id uint))
  (let
    (
      (complaint (unwrap! (get-complaint complaint-id) err-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (is-reviewer tx-sender) err-unauthorized)
    (asserts! (is-eq (get status complaint) status-resolved) err-invalid-status)
    
    (map-set complaints
      { complaint-id: complaint-id }
      (merge complaint {
        status: status-closed,
        updated-at: current-block
      })
    )
    
    (var-set total-closed (+ (var-get total-closed) u1))
    
    (ok true)
  )
)

(define-public (submit-satisfaction-rating (complaint-id uint) (rating uint))
  (let
    (
      (complaint (unwrap! (get-complaint complaint-id) err-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq (get complainant complaint) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status complaint) status-resolved) err-invalid-status)
    (asserts! (is-valid-rating rating) err-invalid-rating)
    
    (map-set complaints
      { complaint-id: complaint-id }
      (merge complaint {
        satisfaction-rating: (some rating),
        updated-at: current-block
      })
    )
    
    (ok true)
  )
)

(define-public (update-complaint-priority (complaint-id uint) (new-priority uint))
  (let
    (
      (complaint (unwrap! (get-complaint complaint-id) err-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (is-reviewer tx-sender) err-unauthorized)
    (asserts! (is-valid-priority new-priority) err-invalid-priority)
    (asserts! (not (is-eq (get status complaint) status-closed)) err-complaint-closed)
    
    (map-set complaints
      { complaint-id: complaint-id }
      (merge complaint {
        priority: new-priority,
        updated-at: current-block
      })
    )
    
    (ok true)
  )
)

(define-public (set-user-role (user principal) (new-role uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts!
      (or
        (is-eq new-role role-citizen)
        (is-eq new-role role-reviewer)
        (is-eq new-role role-administrator)
      )
      err-invalid-role
    )
    
    (map-set user-roles { user: user } { role: new-role })
    (ok true)
  )
)

(define-public (reject-complaint (complaint-id uint) (rejection-reason (string-utf8 300)))
  (let
    (
      (complaint (unwrap! (get-complaint complaint-id) err-not-found))
      (new-update-id (+ (var-get update-id-nonce) u1))
      (current-block stacks-block-height)
    )
    (asserts! (is-reviewer tx-sender) err-unauthorized)
    (asserts! (is-eq (get status complaint) status-filed) err-invalid-status)
    
    (map-set complaints
      { complaint-id: complaint-id }
      (merge complaint {
        status: status-rejected,
        updated-at: current-block
      })
    )
    
    (map-set complaint-updates
      { update-id: new-update-id }
      {
        complaint-id: complaint-id,
        previous-status: (get status complaint),
        new-status: status-rejected,
        updated-by: tx-sender,
        update-notes: rejection-reason,
        timestamp: current-block
      }
    )
    
    (var-set update-id-nonce new-update-id)
    
    (ok true)
  )
)

;; title: complaint-tracker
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

