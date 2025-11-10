;; infection-surveillance-monitor
;; Track infection rates, detect outbreaks, coordinate control measures,
;; analyze trends, and report to public health authorities

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-data (err u105))

;; Infection types
(define-constant type-surgical-site u1)
(define-constant type-bloodstream u2)
(define-constant type-pneumonia u3)
(define-constant type-urinary-tract u4)
(define-constant type-c-diff u5)
(define-constant type-mrsa u6)
(define-constant type-other u7)

;; Control measure status
(define-constant status-planned u0)
(define-constant status-active u1)
(define-constant status-completed u2)
(define-constant status-ineffective u3)

;; Outbreak threshold
(define-constant outbreak-threshold u5)

;; Data Variables
(define-data-var infection-counter uint u0)
(define-data-var control-measure-counter uint u0)
(define-data-var report-counter uint u0)
(define-data-var outbreak-counter uint u0)

;; Data Maps
(define-map infections
    uint
    {
        facility-id: (string-ascii 100),
        unit: (string-ascii 100),
        infection-type: uint,
        patient-id: (string-ascii 50),
        onset-date: uint,
        reported-by: principal,
        reporting-date: uint,
        is-outbreak-related: bool,
        notes: (string-ascii 500)
    }
)

(define-map control-measures
    uint
    {
        facility-id: (string-ascii 100),
        measure-description: (string-ascii 500),
        implemented-by: principal,
        start-date: uint,
        end-date: (optional uint),
        status: uint,
        effectiveness-rating: (optional uint),
        target-infection-type: uint
    }
)

(define-map outbreaks
    uint
    {
        facility-id: (string-ascii 100),
        unit: (string-ascii 100),
        infection-type: uint,
        detection-date: uint,
        total-cases: uint,
        is-active: bool,
        resolution-date: (optional uint),
        detected-by: principal
    }
)

(define-map public-health-reports
    uint
    {
        facility-id: (string-ascii 100),
        reporting-period-start: uint,
        reporting-period-end: uint,
        total-infections: uint,
        total-outbreaks: uint,
        submitted-by: principal,
        submission-date: uint,
        authority: (string-ascii 100)
    }
)

(define-map infection-control-staff
    principal
    {
        name: (string-ascii 100),
        facility-id: (string-ascii 100),
        authorized: bool
    }
)

(define-map facility-units
    { facility-id: (string-ascii 100), unit: (string-ascii 100) }
    { infection-count: uint, last-updated: uint }
)

;; Authorization Functions
(define-private (is-contract-owner)
    (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-staff)
    (match (map-get? infection-control-staff tx-sender)
        staff (get authorized staff)
        false
    )
)

;; Public Functions

;; Register infection control staff
(define-public (register-staff (staff-address principal)
                               (name (string-ascii 100))
                               (facility-id (string-ascii 100)))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (map-set infection-control-staff staff-address
            {
                name: name,
                facility-id: facility-id,
                authorized: true
            }
        )
        (ok true)
    )
)

;; Revoke staff authorization
(define-public (revoke-staff-authorization (staff-address principal))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (match (map-get? infection-control-staff staff-address)
            staff (map-set infection-control-staff staff-address
                (merge staff { authorized: false })
            )
            false
        )
        (ok true)
    )
)

;; Record infection
(define-public (record-infection (facility-id (string-ascii 100))
                                (unit (string-ascii 100))
                                (infection-type uint)
                                (patient-id (string-ascii 50))
                                (onset-date uint)
                                (notes (string-ascii 500)))
    (let
        (
            (infection-id (+ (var-get infection-counter) u1))
            (unit-key { facility-id: facility-id, unit: unit })
            (unit-data (default-to { infection-count: u0, last-updated: u0 }
                        (map-get? facility-units unit-key)))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (asserts! (> (len facility-id) u0) err-invalid-data)
        (asserts! (> (len unit) u0) err-invalid-data)
        (asserts! (<= infection-type type-other) err-invalid-data)
        (map-set infections infection-id
            {
                facility-id: facility-id,
                unit: unit,
                infection-type: infection-type,
                patient-id: patient-id,
                onset-date: onset-date,
                reported-by: tx-sender,
                reporting-date: stacks-block-height,
                is-outbreak-related: false,
                notes: notes
            }
        )
        (map-set facility-units unit-key
            {
                infection-count: (+ (get infection-count unit-data) u1),
                last-updated: stacks-block-height
            }
        )
        (var-set infection-counter infection-id)
        (ok infection-id)
    )
)

;; Declare outbreak
(define-public (declare-outbreak (facility-id (string-ascii 100))
                                (unit (string-ascii 100))
                                (infection-type uint)
                                (total-cases uint))
    (let
        (
            (outbreak-id (+ (var-get outbreak-counter) u1))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (asserts! (>= total-cases outbreak-threshold) err-invalid-data)
        (map-set outbreaks outbreak-id
            {
                facility-id: facility-id,
                unit: unit,
                infection-type: infection-type,
                detection-date: stacks-block-height,
                total-cases: total-cases,
                is-active: true,
                resolution-date: none,
                detected-by: tx-sender
            }
        )
        (var-set outbreak-counter outbreak-id)
        (ok outbreak-id)
    )
)

;; Resolve outbreak
(define-public (resolve-outbreak (outbreak-id uint))
    (let
        (
            (outbreak (unwrap! (map-get? outbreaks outbreak-id) err-not-found))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (map-set outbreaks outbreak-id
            (merge outbreak {
                is-active: false,
                resolution-date: (some stacks-block-height)
            })
        )
        (ok true)
    )
)

;; Implement control measure
(define-public (implement-control-measure (facility-id (string-ascii 100))
                                         (measure-description (string-ascii 500))
                                         (target-infection-type uint))
    (let
        (
            (measure-id (+ (var-get control-measure-counter) u1))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (asserts! (> (len measure-description) u0) err-invalid-data)
        (map-set control-measures measure-id
            {
                facility-id: facility-id,
                measure-description: measure-description,
                implemented-by: tx-sender,
                start-date: stacks-block-height,
                end-date: none,
                status: status-active,
                effectiveness-rating: none,
                target-infection-type: target-infection-type
            }
        )
        (var-set control-measure-counter measure-id)
        (ok measure-id)
    )
)

;; Update control measure status
(define-public (update-control-measure (measure-id uint)
                                      (new-status uint)
                                      (effectiveness-rating uint))
    (let
        (
            (measure (unwrap! (map-get? control-measures measure-id) err-not-found))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (asserts! (<= new-status status-ineffective) err-invalid-data)
        (map-set control-measures measure-id
            (merge measure {
                status: new-status,
                end-date: (some stacks-block-height),
                effectiveness-rating: (some effectiveness-rating)
            })
        )
        (ok true)
    )
)

;; Submit public health report
(define-public (submit-public-health-report (facility-id (string-ascii 100))
                                           (period-start uint)
                                           (period-end uint)
                                           (total-infections uint)
                                           (total-outbreaks uint)
                                           (authority (string-ascii 100)))
    (let
        (
            (report-id (+ (var-get report-counter) u1))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (map-set public-health-reports report-id
            {
                facility-id: facility-id,
                reporting-period-start: period-start,
                reporting-period-end: period-end,
                total-infections: total-infections,
                total-outbreaks: total-outbreaks,
                submitted-by: tx-sender,
                submission-date: stacks-block-height,
                authority: authority
            }
        )
        (var-set report-counter report-id)
        (ok report-id)
    )
)

;; Mark infection as outbreak-related
(define-public (mark-infection-outbreak-related (infection-id uint) (outbreak-related bool))
    (let
        (
            (infection (unwrap! (map-get? infections infection-id) err-not-found))
        )
        (asserts! (is-authorized-staff) err-unauthorized)
        (map-set infections infection-id
            (merge infection { is-outbreak-related: outbreak-related })
        )
        (ok true)
    )
)

;; Read-only Functions

(define-read-only (get-infection (infection-id uint))
    (ok (map-get? infections infection-id))
)

(define-read-only (get-outbreak (outbreak-id uint))
    (ok (map-get? outbreaks outbreak-id))
)

(define-read-only (get-control-measure (measure-id uint))
    (ok (map-get? control-measures measure-id))
)

(define-read-only (get-public-health-report (report-id uint))
    (ok (map-get? public-health-reports report-id))
)

(define-read-only (get-staff-info (staff-address principal))
    (ok (map-get? infection-control-staff staff-address))
)

(define-read-only (get-unit-infection-count (facility-id (string-ascii 100))
                                            (unit (string-ascii 100)))
    (ok (map-get? facility-units { facility-id: facility-id, unit: unit }))
)

(define-read-only (get-infection-counter)
    (ok (var-get infection-counter))
)

(define-read-only (get-outbreak-counter)
    (ok (var-get outbreak-counter))
)

(define-read-only (get-control-measure-counter)
    (ok (var-get control-measure-counter))
)

(define-read-only (get-report-counter)
    (ok (var-get report-counter))
)

(define-read-only (get-contract-owner)
    (ok contract-owner)
)

(define-read-only (check-outbreak-threshold (facility-id (string-ascii 100))
                                            (unit (string-ascii 100)))
    (match (map-get? facility-units { facility-id: facility-id, unit: unit })
        unit-data
        (ok {
            at-threshold: (>= (get infection-count unit-data) outbreak-threshold),
            current-count: (get infection-count unit-data),
            threshold: outbreak-threshold
        })
        (ok {
            at-threshold: false,
            current-count: u0,
            threshold: outbreak-threshold
        })
    )
)

