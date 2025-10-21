;; Calendar Blocking Optimization Engine Contract
;; Schedules 'deep work' sessions that get immediately interrupted by Slack notifications

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_SESSION_NOT_FOUND (err u201))
(define-constant ERR_INVALID_DURATION (err u202))
(define-constant ERR_SESSION_ALREADY_COMPLETED (err u203))
(define-constant ERR_INVALID_FOCUS_SCORE (err u204))
(define-constant ERR_INTERRUPTION_NOT_FOUND (err u205))
(define-constant MIN_DURATION_MINUTES u15)
(define-constant MAX_DURATION_MINUTES u480) ;; 8 hours
(define-constant PERFECT_FOCUS_SCORE u100)
(define-constant INTERRUPTION_PENALTY u5)
(define-constant COMPLETION_BONUS u10)
(define-constant OPTIMAL_SESSION_DURATION u120) ;; 2 hours

;; Data Variables
(define-data-var session-counter uint u0)
(define-data-var interruption-counter uint u0)
(define-data-var total-sessions uint u0)
(define-data-var total-interruptions uint u0)
(define-data-var total-focus-minutes uint u0)
(define-data-var total-planned-minutes uint u0)

;; Interruption Types
(define-constant INTERRUPTION_SLACK "slack")
(define-constant INTERRUPTION_EMAIL "email")
(define-constant INTERRUPTION_MEETING "meeting")
(define-constant INTERRUPTION_SOCIAL_MEDIA "social-media")
(define-constant INTERRUPTION_PHONE "phone")
(define-constant INTERRUPTION_BATHROOM "bathroom")
(define-constant INTERRUPTION_SNACK "snack")
(define-constant INTERRUPTION_RANDOM_THOUGHT "random-thought")
(define-constant INTERRUPTION_OTHER "other")

;; Data Structures
(define-map deep-work-sessions
  uint
  {
    id: uint,
    creator: principal,
    session-name: (string-ascii 100),
    planned-duration-minutes: uint,
    actual-duration-minutes: uint,
    task-description: (string-ascii 300),
    scheduled-start: uint,
    actual-start: (optional uint),
    actual-end: (optional uint),
    is-completed: bool,
    focus-score: uint,
    interruption-count: uint,
    completion-percentage: uint,
    notes: (optional (string-ascii 500))
  }
)

(define-map session-interruptions
  uint
  {
    id: uint,
    session-id: uint,
    interruption-type: (string-ascii 20),
    description: (string-ascii 200),
    occurred-at: uint,
    duration-minutes: uint,
    recovery-time-minutes: uint,
    severity-level: uint ;; 1-5 scale
  }
)

(define-map user-productivity-stats
  principal
  {
    total-sessions: uint,
    completed-sessions: uint,
    total-planned-minutes: uint,
    total-actual-minutes: uint,
    average-focus-score: uint,
    total-interruptions: uint,
    productivity-rating: (string-ascii 25),
    best-time-block: (optional (string-ascii 50)),
    worst-distraction: (optional (string-ascii 20))
  }
)

(define-map interruption-statistics
  (string-ascii 20)
  {
    interruption-type: (string-ascii 20),
    total-occurrences: uint,
    average-duration: uint,
    average-recovery-time: uint,
    impact-score: uint
  }
)

(define-map user-sessions
  principal
  (list 200 uint)
)

(define-map session-interruption-list
  uint
  (list 50 uint)
)

;; Private Functions
(define-private (calculate-focus-score (planned-duration uint) (actual-duration uint) (interruption-count uint))
  (let (
    (duration-ratio (if (> planned-duration u0)
                     (let ((ratio (/ (* actual-duration u100) planned-duration)))
                       (if (<= ratio u100) ratio u100))
                     u0))
    (interruption-penalty (* interruption-count INTERRUPTION_PENALTY))
    (base-score (if (>= duration-ratio interruption-penalty)
                   (- duration-ratio interruption-penalty)
                   u0))
  )
    (if (<= base-score PERFECT_FOCUS_SCORE) base-score PERFECT_FOCUS_SCORE)
  )
)

(define-private (calculate-productivity-rating (average-focus-score uint))
  (if (>= average-focus-score u90)
    "Productivity Zen Master"
    (if (>= average-focus-score u75)
      "Focus Champion"
      (if (>= average-focus-score u60)
        "Decent Concentrator"
        (if (>= average-focus-score u40)
          "Easily Distracted"
          "Attention Deficit"
        )
      )
    )
  )
)

(define-private (update-interruption-stats (interruption-type (string-ascii 20)) (duration uint) (recovery-time uint))
  (let (
    (existing-stats (map-get? interruption-statistics interruption-type))
  )
    (match existing-stats
      stats
      (let (
        (new-count (+ (get total-occurrences stats) u1))
        (new-avg-duration (/ (+ (* (get average-duration stats) (get total-occurrences stats)) duration) new-count))
        (new-avg-recovery (/ (+ (* (get average-recovery-time stats) (get total-occurrences stats)) recovery-time) new-count))
      )
        (map-set interruption-statistics interruption-type
          (merge stats {
            total-occurrences: new-count,
            average-duration: new-avg-duration,
            average-recovery-time: new-avg-recovery,
            impact-score: (+ new-avg-duration new-avg-recovery)
          })
        )
      )
      ;; Create new stats entry
      (map-set interruption-statistics interruption-type {
        interruption-type: interruption-type,
        total-occurrences: u1,
        average-duration: duration,
        average-recovery-time: recovery-time,
        impact-score: (+ duration recovery-time)
      })
    )
  )
)

;; Public Functions
(define-public (schedule-deep-work (session-name (string-ascii 100)) (planned-duration-minutes uint) (task-description (string-ascii 300)))
  (let (
    (session-id (+ (var-get session-counter) u1))
  )
    ;; Validate duration
    (asserts! (and (>= planned-duration-minutes MIN_DURATION_MINUTES) (<= planned-duration-minutes MAX_DURATION_MINUTES)) ERR_INVALID_DURATION)
    
    ;; Create deep work session
    (map-set deep-work-sessions session-id {
      id: session-id,
      creator: tx-sender,
      session-name: session-name,
      planned-duration-minutes: planned-duration-minutes,
      actual-duration-minutes: u0,
      task-description: task-description,
      scheduled-start: burn-block-height,
      actual-start: none,
      actual-end: none,
      is-completed: false,
      focus-score: u0,
      interruption-count: u0,
      completion-percentage: u0,
      notes: none
    })
    
    ;; Update counters
    (var-set session-counter session-id)
    (var-set total-sessions (+ (var-get total-sessions) u1))
    (var-set total-planned-minutes (+ (var-get total-planned-minutes) planned-duration-minutes))
    
    ;; Update user sessions list
    (let (
      (user-sessions-list (default-to (list) (map-get? user-sessions tx-sender)))
    )
      (map-set user-sessions tx-sender
        (unwrap! (as-max-len? (append user-sessions-list session-id) u200) ERR_UNAUTHORIZED)
      )
    )
    
    ;; Initialize empty interruption list for session
    (map-set session-interruption-list session-id (list))
    
    (ok session-id)
  )
)

(define-public (start-session (session-id uint))
  (let (
    (session (unwrap! (map-get? deep-work-sessions session-id) ERR_SESSION_NOT_FOUND))
  )
    ;; Check authorization
    (asserts! (is-eq (get creator session) tx-sender) ERR_UNAUTHORIZED)
    
    ;; Update session with actual start time
    (map-set deep-work-sessions session-id
      (merge session {
        actual-start: (some burn-block-height)
      })
    )
    
    (ok true)
  )
)

(define-public (log-interruption (session-id uint) (interruption-type (string-ascii 20)) (description (string-ascii 200)) (duration-minutes uint) (recovery-time-minutes uint) (severity-level uint))
  (let (
    (session (unwrap! (map-get? deep-work-sessions session-id) ERR_SESSION_NOT_FOUND))
    (interruption-id (+ (var-get interruption-counter) u1))
  )
    ;; Check authorization
    (asserts! (is-eq (get creator session) tx-sender) ERR_UNAUTHORIZED)
    
    ;; Validate severity level (1-5)
    (asserts! (and (>= severity-level u1) (<= severity-level u5)) ERR_INVALID_FOCUS_SCORE)
    
    ;; Create interruption record
    (map-set session-interruptions interruption-id {
      id: interruption-id,
      session-id: session-id,
      interruption-type: interruption-type,
      description: description,
      occurred-at: burn-block-height,
      duration-minutes: duration-minutes,
      recovery-time-minutes: recovery-time-minutes,
      severity-level: severity-level
    })
    
    ;; Update session interruption count
    (map-set deep-work-sessions session-id
      (merge session {
        interruption-count: (+ (get interruption-count session) u1)
      })
    )
    
    ;; Add interruption to session's interruption list
    (let (
      (current-interruptions (default-to (list) (map-get? session-interruption-list session-id)))
    )
      (map-set session-interruption-list session-id
        (unwrap! (as-max-len? (append current-interruptions interruption-id) u50) ERR_UNAUTHORIZED)
      )
    )
    
    ;; Update counters
    (var-set interruption-counter interruption-id)
    (var-set total-interruptions (+ (var-get total-interruptions) u1))
    
    ;; Update interruption statistics
    (update-interruption-stats interruption-type duration-minutes recovery-time-minutes)
    
    (ok interruption-id)
  )
)

(define-public (complete-session (session-id uint) (actual-duration-minutes uint) (completion-percentage uint) (notes (optional (string-ascii 500))))
  (let (
    (session (unwrap! (map-get? deep-work-sessions session-id) ERR_SESSION_NOT_FOUND))
  )
    ;; Check authorization
    (asserts! (is-eq (get creator session) tx-sender) ERR_UNAUTHORIZED)
    
    ;; Check if not already completed
    (asserts! (not (get is-completed session)) ERR_SESSION_ALREADY_COMPLETED)
    
    ;; Validate completion percentage
    (asserts! (<= completion-percentage u100) ERR_INVALID_FOCUS_SCORE)
    
    ;; Calculate focus score
    (let (
      (focus-score (calculate-focus-score
        (get planned-duration-minutes session)
        actual-duration-minutes
        (get interruption-count session)
      ))
    )
      ;; Update session
      (map-set deep-work-sessions session-id
        (merge session {
          actual-duration-minutes: actual-duration-minutes,
          actual-end: (some burn-block-height),
          is-completed: true,
          focus-score: focus-score,
          completion-percentage: completion-percentage,
          notes: notes
        })
      )
      
      ;; Update global stats
      (var-set total-focus-minutes (+ (var-get total-focus-minutes) actual-duration-minutes))
      
      ;; Update user productivity stats
      (unwrap-panic (update-user-productivity-stats tx-sender session-id focus-score))
      
      (ok focus-score)
    )
  )
)

(define-public (update-user-productivity-stats (user principal) (session-id uint) (focus-score uint))
  (let (
    (current-stats (default-to {
      total-sessions: u0,
      completed-sessions: u0,
      total-planned-minutes: u0,
      total-actual-minutes: u0,
      average-focus-score: u0,
      total-interruptions: u0,
      productivity-rating: "Attention Deficit",
      best-time-block: none,
      worst-distraction: none
    } (map-get? user-productivity-stats user)))
    (session (unwrap! (map-get? deep-work-sessions session-id) ERR_SESSION_NOT_FOUND))
  )
    (let (
      (new-completed (+ (get completed-sessions current-stats) u1))
      (new-total-planned (+ (get total-planned-minutes current-stats) (get planned-duration-minutes session)))
      (new-total-actual (+ (get total-actual-minutes current-stats) (get actual-duration-minutes session)))
      (new-total-interruptions (+ (get total-interruptions current-stats) (get interruption-count session)))
      (new-avg-focus (/ (+ (* (get average-focus-score current-stats) (get completed-sessions current-stats)) focus-score) new-completed))
    )
      (map-set user-productivity-stats user
        (merge current-stats {
          total-sessions: (+ (get total-sessions current-stats) u1),
          completed-sessions: new-completed,
          total-planned-minutes: new-total-planned,
          total-actual-minutes: new-total-actual,
          average-focus-score: new-avg-focus,
          total-interruptions: new-total-interruptions,
          productivity-rating: (calculate-productivity-rating new-avg-focus)
        })
      )
      (ok true)
    )
  )
)

;; Read-only Functions
(define-read-only (get-session (session-id uint))
  (map-get? deep-work-sessions session-id)
)

(define-read-only (get-interruption (interruption-id uint))
  (map-get? session-interruptions interruption-id)
)

(define-read-only (get-user-productivity-stats (user principal))
  (map-get? user-productivity-stats user)
)

(define-read-only (get-user-sessions (user principal))
  (map-get? user-sessions user)
)

(define-read-only (get-session-interruptions (session-id uint))
  (map-get? session-interruption-list session-id)
)

(define-read-only (get-interruption-stats (interruption-type (string-ascii 20)))
  (map-get? interruption-statistics interruption-type)
)

(define-read-only (calculate-focus-score-preview (planned-duration uint) (actual-duration uint) (interruption-count uint))
  (calculate-focus-score planned-duration actual-duration interruption-count)
)

(define-read-only (get-optimal-session-duration)
  OPTIMAL_SESSION_DURATION
)

(define-read-only (get-global-stats)
  {
    total-sessions: (var-get total-sessions),
    total-interruptions: (var-get total-interruptions),
    total-focus-minutes: (var-get total-focus-minutes),
    total-planned-minutes: (var-get total-planned-minutes),
    average-efficiency: (if (> (var-get total-planned-minutes) u0)
                         (/ (* (var-get total-focus-minutes) u100) (var-get total-planned-minutes))
                         u0),
    interruptions-per-session: (if (> (var-get total-sessions) u0)
                                (/ (var-get total-interruptions) (var-get total-sessions))
                                u0)
  }
)

(define-read-only (generate-optimization-report (user principal))
  (match (map-get? user-productivity-stats user)
    stats
    (let (
      (efficiency (if (> (get total-planned-minutes stats) u0)
                    (/ (* (get total-actual-minutes stats) u100) (get total-planned-minutes stats))
                    u0))
      (interruption-rate (if (> (get completed-sessions stats) u0)
                          (/ (get total-interruptions stats) (get completed-sessions stats))
                          u0))
    )
      (ok {
        user: user,
        total-sessions: (get total-sessions stats),
        completion-rate: (if (> (get total-sessions stats) u0)
                          (/ (* (get completed-sessions stats) u100) (get total-sessions stats))
                          u0),
        efficiency-percentage: efficiency,
        average-focus-score: (get average-focus-score stats),
        productivity-rating: (get productivity-rating stats),
        interruption-rate: interruption-rate,
        recommendation: (if (>= (get average-focus-score stats) u75)
                         "Great focus! Keep up the excellent work."
                         (if (>= interruption-rate u5)
                           "Too many interruptions. Try airplane mode."
                           "Consider shorter, more frequent sessions."
                         )
                       )
      })
    )
    (err ERR_UNAUTHORIZED)
  )
)

;; title: calendar-blocking-optimization-engine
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

