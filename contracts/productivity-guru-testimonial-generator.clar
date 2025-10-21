;; Productivity Guru Testimonial Generator Contract
;; Tracks enthusiastic reviews for workflow systems that users will inevitably abandon

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_TESTIMONIAL_NOT_FOUND (err u101))
(define-constant ERR_INVALID_RATING (err u102))
(define-constant ERR_SYSTEM_NOT_FOUND (err u103))
(define-constant ERR_ALREADY_ABANDONED (err u104))
(define-constant ERR_GURU_NOT_FOUND (err u105))
(define-constant MAX_RATING u10)
(define-constant MIN_RATING u1)
(define-constant INITIAL_GURU_SCORE u100)
(define-constant ABANDONMENT_PENALTY u10)
(define-constant TESTIMONIAL_REWARD u5)

;; Data Variables
(define-data-var testimonial-counter uint u0)
(define-data-var guru-counter uint u0)
(define-data-var system-counter uint u0)
(define-data-var total-testimonials uint u0)
(define-data-var total-abandonments uint u0)

;; Data Structures
(define-map testimonials
  uint
  {
    id: uint,
    creator: principal,
    system-name: (string-ascii 50),
    testimonial-text: (string-ascii 500),
    rating: uint,
    created-at: uint,
    is-abandoned: bool,
    abandonment-date: (optional uint),
    abandonment-reason: (optional (string-ascii 200))
  }
)

(define-map productivity-systems
  (string-ascii 50)
  {
    name: (string-ascii 50),
    total-testimonials: uint,
    total-abandonments: uint,
    average-rating: uint,
    average-lifespan-days: uint,
    created-at: uint
  }
)

(define-map productivity-gurus
  principal
  {
    username: (string-ascii 30),
    total-testimonials: uint,
    total-abandonments: uint,
    guru-score: uint,
    reputation-level: (string-ascii 20),
    joined-at: uint,
    favorite-system: (optional (string-ascii 50))
  }
)

(define-map user-testimonials
  principal
  (list 100 uint)
)

(define-map system-testimonials
  (string-ascii 50)
  (list 200 uint)
)

;; Private Functions
(define-private (calculate-guru-reputation (score uint))
  (if (>= score u500)
    "Legendary Master"
    (if (>= score u300)
      "Expert Guru"
      (if (>= score u200)
        "Advanced User"
        (if (>= score u100)
          "Intermediate"
          "Novice"
        )
      )
    )
  )
)

(define-private (calculate-average-rating (system-name (string-ascii 50)))
  (let (
    (system-data (unwrap! (map-get? productivity-systems system-name) u0))
    (testimonial-count (get total-testimonials system-data))
  )
    (if (is-eq testimonial-count u0)
      u0
      (/ (* (get average-rating system-data) testimonial-count) testimonial-count)
    )
  )
)

(define-private (update-system-stats (system-name (string-ascii 50)) (new-rating uint))
  (let (
    (existing-system (map-get? productivity-systems system-name))
  )
    (match existing-system
      system-data
      (let (
        (current-total (get total-testimonials system-data))
        (current-avg (get average-rating system-data))
        (new-total (+ current-total u1))
        (new-avg (/ (+ (* current-avg current-total) new-rating) new-total))
      )
        (begin
          (map-set productivity-systems system-name
            (merge system-data {
              total-testimonials: new-total,
              average-rating: new-avg
            })
          )
          true
        )
      )
      ;; Create new system entry
      (begin
        (map-set productivity-systems system-name {
          name: system-name,
          total-testimonials: u1,
          total-abandonments: u0,
          average-rating: new-rating,
          average-lifespan-days: u0,
          created-at: burn-block-height
        })
        true
      )
    )
  )
)

;; Public Functions
(define-public (create-testimonial (system-name (string-ascii 50)) (testimonial-text (string-ascii 500)) (rating uint))
  (let (
    (testimonial-id (+ (var-get testimonial-counter) u1))
  )
    ;; Validate rating
    (asserts! (and (>= rating MIN_RATING) (<= rating MAX_RATING)) ERR_INVALID_RATING)
    
    ;; Create testimonial
    (map-set testimonials testimonial-id {
      id: testimonial-id,
      creator: tx-sender,
      system-name: system-name,
      testimonial-text: testimonial-text,
      rating: rating,
      created-at: burn-block-height,
      is-abandoned: false,
      abandonment-date: none,
      abandonment-reason: none
    })
    
    ;; Update counters
    (var-set testimonial-counter testimonial-id)
    (var-set total-testimonials (+ (var-get total-testimonials) u1))
    
    ;; Update system statistics
    (update-system-stats system-name rating)
    
    ;; Update user testimonials list
    (let (
      (user-testimonials-list (default-to (list) (map-get? user-testimonials tx-sender)))
    )
      (map-set user-testimonials tx-sender
        (unwrap! (as-max-len? (append user-testimonials-list testimonial-id) u100) ERR_UNAUTHORIZED)
      )
    )
    
    ;; Update system testimonials list
    (let (
      (system-testimonials-list (default-to (list) (map-get? system-testimonials system-name)))
    )
      (map-set system-testimonials system-name
        (unwrap! (as-max-len? (append system-testimonials-list testimonial-id) u200) ERR_UNAUTHORIZED)
      )
    )
    
    ;; Update or create guru profile
    (unwrap-panic (update-guru-profile tx-sender system-name true))
    
    (ok testimonial-id)
  )
)

(define-public (register-guru (username (string-ascii 30)))
  (let (
    (existing-guru (map-get? productivity-gurus tx-sender))
  )
    (match existing-guru
      guru-data
      (err ERR_UNAUTHORIZED) ;; Already registered
      (begin
        (map-set productivity-gurus tx-sender {
          username: username,
          total-testimonials: u0,
          total-abandonments: u0,
          guru-score: INITIAL_GURU_SCORE,
          reputation-level: (calculate-guru-reputation INITIAL_GURU_SCORE),
          joined-at: burn-block-height,
          favorite-system: none
        })
        (var-set guru-counter (+ (var-get guru-counter) u1))
        (ok true)
      )
    )
  )
)

(define-public (track-abandonment (testimonial-id uint) (reason (string-ascii 200)))
  (let (
    (testimonial (unwrap! (map-get? testimonials testimonial-id) ERR_TESTIMONIAL_NOT_FOUND))
  )
    ;; Check if user owns the testimonial
    (asserts! (is-eq (get creator testimonial) tx-sender) ERR_UNAUTHORIZED)
    
    ;; Check if already abandoned
    (asserts! (not (get is-abandoned testimonial)) ERR_ALREADY_ABANDONED)
    
    ;; Update testimonial with abandonment info
    (map-set testimonials testimonial-id
      (merge testimonial {
        is-abandoned: true,
        abandonment-date: (some burn-block-height),
        abandonment-reason: (some reason)
      })
    )
    
    ;; Update system abandonment stats
    (let (
      (system-name (get system-name testimonial))
      (system-data (unwrap! (map-get? productivity-systems system-name) ERR_SYSTEM_NOT_FOUND))
    )
      (map-set productivity-systems system-name
        (merge system-data {
          total-abandonments: (+ (get total-abandonments system-data) u1)
        })
      )
    )
    
    ;; Update guru profile with abandonment penalty
    (unwrap-panic (update-guru-profile tx-sender (get system-name testimonial) false))
    
    ;; Update global counters
    (var-set total-abandonments (+ (var-get total-abandonments) u1))
    
    (ok true)
  )
)

(define-public (update-guru-profile (user principal) (system-name (string-ascii 50)) (is-testimonial bool))
  (let (
    (guru-data (default-to {
      username: "",
      total-testimonials: u0,
      total-abandonments: u0,
      guru-score: INITIAL_GURU_SCORE,
      reputation-level: "Novice",
      joined-at: burn-block-height,
      favorite-system: none
    } (map-get? productivity-gurus user)))
  )
    (let (
      (new-testimonials (if is-testimonial (+ (get total-testimonials guru-data) u1) (get total-testimonials guru-data)))
      (new-abandonments (if is-testimonial (get total-abandonments guru-data) (+ (get total-abandonments guru-data) u1)))
      (score-change (if is-testimonial TESTIMONIAL_REWARD (- u0 ABANDONMENT_PENALTY)))
      (new-score (if (>= (get guru-score guru-data) ABANDONMENT_PENALTY)
                   (if is-testimonial 
                     (+ (get guru-score guru-data) score-change)
                     (- (get guru-score guru-data) ABANDONMENT_PENALTY)
                   )
                   u0
                 ))
    )
      (map-set productivity-gurus user
        (merge guru-data {
          total-testimonials: new-testimonials,
          total-abandonments: new-abandonments,
          guru-score: new-score,
          reputation-level: (calculate-guru-reputation new-score),
          favorite-system: (some system-name)
        })
      )
      (ok true)
    )
  )
)

;; Read-only Functions
(define-read-only (get-testimonial (testimonial-id uint))
  (map-get? testimonials testimonial-id)
)

(define-read-only (get-system-info (system-name (string-ascii 50)))
  (map-get? productivity-systems system-name)
)

(define-read-only (get-guru-profile (user principal))
  (map-get? productivity-gurus user)
)

(define-read-only (get-user-testimonials (user principal))
  (map-get? user-testimonials user)
)

(define-read-only (get-system-testimonials (system-name (string-ascii 50)))
  (map-get? system-testimonials system-name)
)

(define-read-only (get-system-rating (system-name (string-ascii 50)))
  (match (map-get? productivity-systems system-name)
    system-data (ok (get average-rating system-data))
    (err ERR_SYSTEM_NOT_FOUND)
  )
)

(define-read-only (get-contract-stats)
  {
    total-testimonials: (var-get total-testimonials),
    total-abandonments: (var-get total-abandonments),
    total-gurus: (var-get guru-counter),
    total-systems: (var-get system-counter),
    abandonment-rate: (if (> (var-get total-testimonials) u0)
                       (/ (* (var-get total-abandonments) u100) (var-get total-testimonials))
                       u0)
  }
)

(define-read-only (is-system-popular (system-name (string-ascii 50)))
  (match (map-get? productivity-systems system-name)
    system-data (>= (get total-testimonials system-data) u10)
    false
  )
)

(define-read-only (get-abandonment-rate (system-name (string-ascii 50)))
  (match (map-get? productivity-systems system-name)
    system-data
    (let (
      (total (get total-testimonials system-data))
      (abandonments (get total-abandonments system-data))
    )
      (if (> total u0)
        (/ (* abandonments u100) total)
        u0
      )
    )
    u0
  )
)

;; title: productivity-guru-testimonial-generator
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

