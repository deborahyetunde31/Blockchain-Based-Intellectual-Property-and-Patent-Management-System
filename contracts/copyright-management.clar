;; Copyright Management Contract
;; Manages copyright protection and licensing

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u3000))
(define-constant ERR-COPYRIGHT-NOT-FOUND (err u3001))
(define-constant ERR-INVALID-STATUS (err u3002))
(define-constant ERR-INVALID-INPUT (err u3003))
(define-constant ERR-LICENSE-NOT-FOUND (err u3004))
(define-constant ERR-EXPIRED-LICENSE (err u3005))

;; Data Variables
(define-data-var next-copyright-id uint u1)
(define-data-var next-license-id uint u1)
(define-data-var contract-admin principal CONTRACT-OWNER)

;; Data Maps
(define-map copyrights
  { copyright-id: uint }
  {
    owner: principal,
    title: (string-ascii 200),
    description: (string-ascii 1000),
    work-type: (string-ascii 50),
    creation-date: uint,
    registration-date: uint,
    content-hash: (string-ascii 64),
    status: (string-ascii 20),
    duration: uint,
    jurisdiction: (string-ascii 50)
  }
)

(define-map copyright-licenses
  { license-id: uint }
  {
    copyright-id: uint,
    licensor: principal,
    licensee: principal,
    license-type: (string-ascii 50),
    royalty-rate: uint,
    advance-payment: uint,
    start-date: uint,
    end-date: uint,
    territory: (string-ascii 100),
    usage-rights: (string-ascii 200),
    exclusive: bool,
    status: (string-ascii 20)
  }
)

(define-map copyright-ownership
  { copyright-id: uint, owner: principal }
  {
    ownership-percentage: uint,
    acquired-date: uint,
    ownership-type: (string-ascii 50)
  }
)

(define-map dmca-takedowns
  { copyright-id: uint, takedown-id: uint }
  {
    reporter: principal,
    infringing-url: (string-ascii 200),
    description: (string-ascii 500),
    report-date: uint,
    status: (string-ascii 20),
    resolution-date: (optional uint)
  }
)

(define-data-var next-takedown-id uint u1)

;; Public Functions

;; Register copyright
(define-public (register-copyright
  (title (string-ascii 200))
  (description (string-ascii 1000))
  (work-type (string-ascii 50))
  (creation-date uint)
  (content-hash (string-ascii 64))
  (jurisdiction (string-ascii 50)))
  (let
    (
      (copyright-id (var-get next-copyright-id))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (asserts! (> (len title) u0) ERR-INVALID-INPUT)
    (asserts! (> (len description) u0) ERR-INVALID-INPUT)
    (asserts! (> (len content-hash) u0) ERR-INVALID-INPUT)
    (asserts! (<= creation-date current-time) ERR-INVALID-INPUT)

    (map-set copyrights
      { copyright-id: copyright-id }
      {
        owner: tx-sender,
        title: title,
        description: description,
        work-type: work-type,
        creation-date: creation-date,
        registration-date: current-time,
        content-hash: content-hash,
        status: "registered",
        duration: u2208988800000,
        jurisdiction: jurisdiction
      }
    )

    (map-set copyright-ownership
      { copyright-id: copyright-id, owner: tx-sender }
      {
        ownership-percentage: u100,
        acquired-date: current-time,
        ownership-type: "original-author"
      }
    )

    (var-set next-copyright-id (+ copyright-id u1))
    (ok copyright-id)
  )
)

;; Create copyright license
(define-public (create-license
  (copyright-id uint)
  (licensee principal)
  (license-type (string-ascii 50))
  (royalty-rate uint)
  (advance-payment uint)
  (duration uint)
  (territory (string-ascii 100))
  (usage-rights (string-ascii 200))
  (exclusive bool))
  (let
    (
      (copyright-data (unwrap! (map-get? copyrights { copyright-id: copyright-id }) ERR-COPYRIGHT-NOT-FOUND))
      (ownership (unwrap! (map-get? copyright-ownership { copyright-id: copyright-id, owner: tx-sender }) ERR-NOT-AUTHORIZED))
      (license-id (var-get next-license-id))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (asserts! (is-eq (get status copyright-data) "registered") ERR-INVALID-STATUS)
    (asserts! (<= royalty-rate u10000) ERR-INVALID-INPUT)
    (asserts! (> duration u0) ERR-INVALID-INPUT)

    (map-set copyright-licenses
      { license-id: license-id }
      {
        copyright-id: copyright-id,
        licensor: tx-sender,
        licensee: licensee,
        license-type: license-type,
        royalty-rate: royalty-rate,
        advance-payment: advance-payment,
        start-date: current-time,
        end-date: (+ current-time duration),
        territory: territory,
        usage-rights: usage-rights,
        exclusive: exclusive,
        status: "active"
      }
    )

    (var-set next-license-id (+ license-id u1))
    (ok license-id)
  )
)

;; Transfer copyright ownership
(define-public (transfer-copyright-ownership
  (copyright-id uint)
  (new-owner principal)
  (percentage uint)
  (ownership-type (string-ascii 50)))
  (let
    (
      (current-ownership (unwrap! (map-get? copyright-ownership { copyright-id: copyright-id, owner: tx-sender }) ERR-NOT-AUTHORIZED))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (asserts! (<= percentage (get ownership-percentage current-ownership)) ERR-INVALID-INPUT)
    (asserts! (> percentage u0) ERR-INVALID-INPUT)

    ;; Update current owner's percentage
    (if (is-eq percentage (get ownership-percentage current-ownership))
      (map-delete copyright-ownership { copyright-id: copyright-id, owner: tx-sender })
      (map-set copyright-ownership
        { copyright-id: copyright-id, owner: tx-sender }
        (merge current-ownership {
          ownership-percentage: (- (get ownership-percentage current-ownership) percentage)
        })
      )
    )

    ;; Set new owner's percentage
    (match (map-get? copyright-ownership { copyright-id: copyright-id, owner: new-owner })
      existing-ownership
      (map-set copyright-ownership
        { copyright-id: copyright-id, owner: new-owner }
        (merge existing-ownership {
          ownership-percentage: (+ (get ownership-percentage existing-ownership) percentage)
        })
      )
      (map-set copyright-ownership
        { copyright-id: copyright-id, owner: new-owner }
        {
          ownership-percentage: percentage,
          acquired-date: current-time,
          ownership-type: ownership-type
        }
      )
    )

    (ok true)
  )
)

;; Update license status
(define-public (update-license-status (license-id uint) (new-status (string-ascii 20)))
  (let
    (
      (license-data (unwrap! (map-get? copyright-licenses { license-id: license-id }) ERR-LICENSE-NOT-FOUND))
    )
    (asserts! (or (is-eq tx-sender (get licensor license-data)) (is-eq tx-sender (get licensee license-data))) ERR-NOT-AUTHORIZED)
    (asserts! (or
      (is-eq new-status "active")
      (is-eq new-status "terminated")
      (is-eq new-status "suspended")
      (is-eq new-status "expired")
    ) ERR-INVALID-INPUT)

    (map-set copyright-licenses
      { license-id: license-id }
      (merge license-data { status: new-status })
    )

    (ok true)
  )
)

;; File DMCA takedown
(define-public (file-dmca-takedown
  (copyright-id uint)
  (infringing-url (string-ascii 200))
  (description (string-ascii 500)))
  (let
    (
      (copyright-data (unwrap! (map-get? copyrights { copyright-id: copyright-id }) ERR-COPYRIGHT-NOT-FOUND))
      (ownership (unwrap! (map-get? copyright-ownership { copyright-id: copyright-id, owner: tx-sender }) ERR-NOT-AUTHORIZED))
      (takedown-id (var-get next-takedown-id))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (asserts! (> (len infringing-url) u0) ERR-INVALID-INPUT)
    (asserts! (> (len description) u0) ERR-INVALID-INPUT)

    (map-set dmca-takedowns
      { copyright-id: copyright-id, takedown-id: takedown-id }
      {
        reporter: tx-sender,
        infringing-url: infringing-url,
        description: description,
        report-date: current-time,
        status: "filed",
        resolution-date: none
      }
    )

    (var-set next-takedown-id (+ takedown-id u1))
    (ok takedown-id)
  )
)

;; Resolve DMCA takedown
(define-public (resolve-dmca-takedown
  (copyright-id uint)
  (takedown-id uint)
  (resolution (string-ascii 20)))
  (let
    (
      (takedown-data (unwrap! (map-get? dmca-takedowns { copyright-id: copyright-id, takedown-id: takedown-id }) ERR-COPYRIGHT-NOT-FOUND))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq resolution "removed") (is-eq resolution "dismissed") (is-eq resolution "counter-notice")) ERR-INVALID-INPUT)

    (map-set dmca-takedowns
      { copyright-id: copyright-id, takedown-id: takedown-id }
      (merge takedown-data {
        status: resolution,
        resolution-date: (some current-time)
      })
    )

    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-copyright (copyright-id uint))
  (map-get? copyrights { copyright-id: copyright-id })
)

(define-read-only (get-copyright-license (license-id uint))
  (map-get? copyright-licenses { license-id: license-id })
)

(define-read-only (get-copyright-ownership (copyright-id uint) (owner principal))
  (map-get? copyright-ownership { copyright-id: copyright-id, owner: owner })
)

(define-read-only (get-dmca-takedown (copyright-id uint) (takedown-id uint))
  (map-get? dmca-takedowns { copyright-id: copyright-id, takedown-id: takedown-id })
)

(define-read-only (is-license-valid (license-id uint))
  (match (map-get? copyright-licenses { license-id: license-id })
    license-data
    (let
      (
        (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
      )
      (and
        (is-eq (get status license-data) "active")
        (< current-time (get end-date license-data))
      )
    )
    false
  )
)

(define-read-only (get-next-copyright-id)
  (var-get next-copyright-id)
)

(define-read-only (get-next-license-id)
  (var-get next-license-id)
)
