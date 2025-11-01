;; newsletter-to-actionable-ratio-gauge
;; Measures how many emails are vibes vs verbs

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-email-type (err u101))
(define-constant err-user-not-found (err u102))
(define-constant err-no-data (err u103))
(define-constant err-invalid-period (err u104))

;; Email type constants
(define-constant EMAIL-TYPE-NEWSLETTER u1)
(define-constant EMAIL-TYPE-ACTIONABLE u2)

;; Data Variables
(define-data-var total-emails-tracked uint u0)
(define-data-var total-users uint u0)

;; Data Maps
(define-map user-email-stats
  principal
  {
    newsletter-count: uint,
    actionable-count: uint,
    total-count: uint,
    last-update-block: uint,
    ratio-percentage: uint
  }
)

(define-map daily-stats
  { user: principal, day: uint }
  {
    newsletter-count: uint,
    actionable-count: uint,
    timestamp: uint
  }
)

(define-map weekly-aggregates
  { user: principal, week: uint }
  {
    total-newsletters: uint,
    total-actionable: uint,
    days-active: uint
  }
)

(define-map user-preferences
  principal
  {
    alert-threshold: uint,
    tracking-enabled: bool,
    created-at: uint
  }
)

;; Private Functions
(define-private (calculate-ratio (newsletter uint) (actionable uint))
  (if (is-eq actionable u0)
    u0
    (/ (* newsletter u100) actionable)
  )
)

(define-private (get-current-day)
  (/ stacks-block-height u144)
)

(define-private (get-current-week)
  (/ stacks-block-height u1008)
)

(define-private (update-daily-stats (user principal) (email-type uint))
  (let
    (
      (current-day (get-current-day))
      (existing-stats (default-to 
        { newsletter-count: u0, actionable-count: u0, timestamp: u0 }
        (map-get? daily-stats { user: user, day: current-day })
      ))
    )
    (begin
      (if (is-eq email-type EMAIL-TYPE-NEWSLETTER)
        (map-set daily-stats
          { user: user, day: current-day }
          {
            newsletter-count: (+ (get newsletter-count existing-stats) u1),
            actionable-count: (get actionable-count existing-stats),
            timestamp: stacks-block-height
          }
        )
        (map-set daily-stats
          { user: user, day: current-day }
          {
            newsletter-count: (get newsletter-count existing-stats),
            actionable-count: (+ (get actionable-count existing-stats) u1),
            timestamp: stacks-block-height
          }
        )
      )
      true
    )
  )
)

(define-private (update-weekly-aggregate (user principal))
  (let
    (
      (current-week (get-current-week))
      (current-day (get-current-day))
      (daily-data (map-get? daily-stats { user: user, day: current-day }))
    )
    (match daily-data
      stats
      (let
        (
          (existing-weekly (default-to
            { total-newsletters: u0, total-actionable: u0, days-active: u0 }
            (map-get? weekly-aggregates { user: user, week: current-week })
          ))
        )
        (map-set weekly-aggregates
          { user: user, week: current-week }
          {
            total-newsletters: (+ (get total-newsletters existing-weekly) (get newsletter-count stats)),
            total-actionable: (+ (get total-actionable existing-weekly) (get actionable-count stats)),
            days-active: (+ (get days-active existing-weekly) u1)
          }
        )
        (ok true)
      )
      (ok false)
    )
  )
)

;; Public Functions
(define-public (initialize-user)
  (let
    (
      (existing-user (map-get? user-email-stats tx-sender))
    )
    (if (is-none existing-user)
      (begin
        (map-set user-email-stats tx-sender
          {
            newsletter-count: u0,
            actionable-count: u0,
            total-count: u0,
            last-update-block: stacks-block-height,
            ratio-percentage: u0
          }
        )
        (map-set user-preferences tx-sender
          {
            alert-threshold: u80,
            tracking-enabled: true,
            created-at: stacks-block-height
          }
        )
        (var-set total-users (+ (var-get total-users) u1))
        (ok true)
      )
      (ok false)
    )
  )
)

(define-public (record-email (email-type uint))
  (let
    (
      (user-stats (unwrap! (map-get? user-email-stats tx-sender) err-user-not-found))
      (is-newsletter (is-eq email-type EMAIL-TYPE-NEWSLETTER))
      (is-actionable (is-eq email-type EMAIL-TYPE-ACTIONABLE))
    )
    (asserts! (or is-newsletter is-actionable) err-invalid-email-type)
    
    (let
      (
        (new-newsletter-count (if is-newsletter 
          (+ (get newsletter-count user-stats) u1)
          (get newsletter-count user-stats)
        ))
        (new-actionable-count (if is-actionable
          (+ (get actionable-count user-stats) u1)
          (get actionable-count user-stats)
        ))
        (new-total (+ (get total-count user-stats) u1))
        (new-ratio (calculate-ratio new-newsletter-count new-actionable-count))
      )
      (map-set user-email-stats tx-sender
        {
          newsletter-count: new-newsletter-count,
          actionable-count: new-actionable-count,
          total-count: new-total,
          last-update-block: stacks-block-height,
          ratio-percentage: new-ratio
        }
      )
      (var-set total-emails-tracked (+ (var-get total-emails-tracked) u1))
      (update-daily-stats tx-sender email-type)
      (ok { ratio: new-ratio, total: new-total })
    )
  )
)

(define-public (set-alert-threshold (threshold uint))
  (let
    (
      (user-prefs (unwrap! (map-get? user-preferences tx-sender) err-user-not-found))
    )
    (asserts! (<= threshold u100) err-invalid-period)
    (map-set user-preferences tx-sender
      (merge user-prefs { alert-threshold: threshold })
    )
    (ok true)
  )
)

(define-public (toggle-tracking (enabled bool))
  (let
    (
      (user-prefs (unwrap! (map-get? user-preferences tx-sender) err-user-not-found))
    )
    (map-set user-preferences tx-sender
      (merge user-prefs { tracking-enabled: enabled })
    )
    (ok true)
  )
)

;; Read-only Functions
(define-read-only (get-user-stats (user principal))
  (ok (map-get? user-email-stats user))
)

(define-read-only (get-daily-stats (user principal) (day uint))
  (ok (map-get? daily-stats { user: user, day: day }))
)

(define-read-only (get-weekly-aggregate (user principal) (week uint))
  (ok (map-get? weekly-aggregates { user: user, week: week }))
)

(define-read-only (get-current-ratio (user principal))
  (match (map-get? user-email-stats user)
    stats (ok (get ratio-percentage stats))
    err-user-not-found
  )
)

(define-read-only (get-user-preferences (user principal))
  (ok (map-get? user-preferences user))
)

(define-read-only (get-total-emails-tracked)
  (ok (var-get total-emails-tracked))
)

(define-read-only (get-total-users)
  (ok (var-get total-users))
)

(define-read-only (check-alert-status (user principal))
  (match (map-get? user-email-stats user)
    stats
    (match (map-get? user-preferences user)
      prefs
      (ok {
        should-alert: (>= (get ratio-percentage stats) (get alert-threshold prefs)),
        current-ratio: (get ratio-percentage stats),
        threshold: (get alert-threshold prefs)
      })
      err-user-not-found
    )
    err-user-not-found
  )
)

;; title: newsletter-to-actionable-ratio-gauge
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

