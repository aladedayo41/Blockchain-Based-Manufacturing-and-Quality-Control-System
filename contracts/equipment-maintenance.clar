;; Equipment Maintenance and Calibration Contract
;; Manages preventive maintenance schedules for manufacturing equipment

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-EQUIPMENT-NOT-FOUND (err u301))
(define-constant ERR-INVALID-INPUT (err u302))
(define-constant ERR-MAINTENANCE-OVERDUE (err u303))
(define-constant ERR-EQUIPMENT-IN-USE (err u304))

;; Data Variables
(define-data-var next-equipment-id uint u1)
(define-data-var next-maintenance-id uint u1)

;; Data Maps
(define-map equipment
  { equipment-id: uint }
  {
    name: (string-ascii 100),
    type: (string-ascii 50),
    manufacturer: (string-ascii 100),
    model: (string-ascii 50),
    serial-number: (string-ascii 50),
    installation-date: uint,
    last-maintenance: uint,
    next-maintenance: uint,
    status: (string-ascii 20),
    location: (string-ascii 100),
    operator: (optional principal)
  }
)

(define-map maintenance-records
  { maintenance-id: uint }
  {
    equipment-id: uint,
    maintenance-type: (string-ascii 50),
    scheduled-date: uint,
    completed-date: uint,
    technician: principal,
    duration-hours: uint,
    parts-replaced: (list 10 (string-ascii 100)),
    notes: (string-ascii 500),
    status: (string-ascii 20)
  }
)

(define-map calibration-records
  { equipment-id: uint, calibration-date: uint }
  {
    technician: principal,
    calibration-standard: (string-ascii 100),
    measurements: (list 10 uint),
    tolerance-met: bool,
    certificate-number: (string-ascii 50),
    next-calibration: uint,
    notes: (string-ascii 300)
  }
)

(define-map technicians
  { technician: principal }
  {
    name: (string-ascii 100),
    certifications: (list 5 (string-ascii 100)),
    specializations: (list 5 (string-ascii 50)),
    active: bool,
    maintenance-count: uint
  }
)

(define-map maintenance-schedules
  { equipment-type: (string-ascii 50) }
  {
    preventive-interval: uint,
    calibration-interval: uint,
    required-certifications: (list 5 (string-ascii 100)),
    estimated-duration: uint
  }
)

;; Authorization Functions
(define-private (is-authorized (caller principal))
  (or (is-eq caller CONTRACT-OWNER)
      (is-some (map-get? technicians { technician: caller }))))

(define-private (is-technician-qualified (technician principal) (equipment-type (string-ascii 50)))
  (match (map-get? technicians { technician: technician })
    tech-data (get active tech-data)
    false))

;; Equipment Management Functions
(define-public (register-equipment (name (string-ascii 100))
                                  (type (string-ascii 50))
                                  (manufacturer (string-ascii 100))
                                  (model (string-ascii 50))
                                  (serial-number (string-ascii 50))
                                  (installation-date uint)
                                  (location (string-ascii 100)))
  (let ((equipment-id (var-get next-equipment-id)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len type) u0) ERR-INVALID-INPUT)
    (asserts! (> installation-date u0) ERR-INVALID-INPUT)

    (let ((maintenance-schedule (map-get? maintenance-schedules { equipment-type: type })))
      (map-set equipment
        { equipment-id: equipment-id }
        {
          name: name,
          type: type,
          manufacturer: manufacturer,
          model: model,
          serial-number: serial-number,
          installation-date: installation-date,
          last-maintenance: installation-date,
          next-maintenance: (+ installation-date
                             (match maintenance-schedule
                               schedule (get preventive-interval schedule)
                               u2160)), ;; Default 90 days
          status: "operational",
          location: location,
          operator: none
        }))

    (var-set next-equipment-id (+ equipment-id u1))
    (ok equipment-id)))

(define-public (schedule-maintenance (equipment-id uint)
                                    (maintenance-type (string-ascii 50))
                                    (scheduled-date uint))
  (let ((equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) ERR-EQUIPMENT-NOT-FOUND))
        (maintenance-id (var-get next-maintenance-id)))
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> scheduled-date block-height) ERR-INVALID-INPUT)

    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      {
        equipment-id: equipment-id,
        maintenance-type: maintenance-type,
        scheduled-date: scheduled-date,
        completed-date: u0,
        technician: tx-sender,
        duration-hours: u0,
        parts-replaced: (list),
        notes: "",
        status: "scheduled"
      })

    (var-set next-maintenance-id (+ maintenance-id u1))
    (ok maintenance-id)))

(define-public (complete-maintenance (maintenance-id uint)
                                    (duration-hours uint)
                                    (parts-replaced (list 10 (string-ascii 100)))
                                    (notes (string-ascii 500)))
  (let ((maintenance (unwrap! (map-get? maintenance-records { maintenance-id: maintenance-id }) ERR-EQUIPMENT-NOT-FOUND)))
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status maintenance) "scheduled") ERR-INVALID-INPUT)

    (let ((equipment-id (get equipment-id maintenance))
          (equipment-data (unwrap! (map-get? equipment { equipment-id: (get equipment-id maintenance) }) ERR-EQUIPMENT-NOT-FOUND)))

      ;; Update maintenance record
      (map-set maintenance-records
        { maintenance-id: maintenance-id }
        (merge maintenance {
          completed-date: block-height,
          duration-hours: duration-hours,
          parts-replaced: parts-replaced,
          notes: notes,
          status: "completed"
        }))

      ;; Update equipment maintenance dates
      (map-set equipment
        { equipment-id: equipment-id }
        (merge equipment-data {
          last-maintenance: block-height,
          next-maintenance: (+ block-height u2160), ;; 90 days default
          status: "operational"
        }))

      (ok true))))

(define-public (record-calibration (equipment-id uint)
                                  (calibration-standard (string-ascii 100))
                                  (measurements (list 10 uint))
                                  (tolerance-met bool)
                                  (certificate-number (string-ascii 50))
                                  (notes (string-ascii 300)))
  (let ((equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) ERR-EQUIPMENT-NOT-FOUND)))
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> (len calibration-standard) u0) ERR-INVALID-INPUT)
    (asserts! (> (len certificate-number) u0) ERR-INVALID-INPUT)

    (map-set calibration-records
      { equipment-id: equipment-id, calibration-date: block-height }
      {
        technician: tx-sender,
        calibration-standard: calibration-standard,
        measurements: measurements,
        tolerance-met: tolerance-met,
        certificate-number: certificate-number,
        next-calibration: (+ block-height u4320), ;; 180 days default
        notes: notes
      })
    (ok true)))

;; Technician Management Functions
(define-public (register-technician (technician principal)
                                   (name (string-ascii 100))
                                   (certifications (list 5 (string-ascii 100)))
                                   (specializations (list 5 (string-ascii 50))))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)

    (map-set technicians
      { technician: technician }
      {
        name: name,
        certifications: certifications,
        specializations: specializations,
        active: true,
        maintenance-count: u0
      })
    (ok true)))

(define-public (set-maintenance-schedule (equipment-type (string-ascii 50))
                                        (preventive-interval uint)
                                        (calibration-interval uint)
                                        (required-certifications (list 5 (string-ascii 100)))
                                        (estimated-duration uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> preventive-interval u0) ERR-INVALID-INPUT)
    (asserts! (> calibration-interval u0) ERR-INVALID-INPUT)

    (map-set maintenance-schedules
      { equipment-type: equipment-type }
      {
        preventive-interval: preventive-interval,
        calibration-interval: calibration-interval,
        required-certifications: required-certifications,
        estimated-duration: estimated-duration
      })
    (ok true)))

;; Equipment Status Functions
(define-public (set-equipment-status (equipment-id uint) (status (string-ascii 20)))
  (let ((equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) ERR-EQUIPMENT-NOT-FOUND)))
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> (len status) u0) ERR-INVALID-INPUT)

    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data { status: status }))
    (ok true)))

;; Read-only Functions
(define-read-only (get-equipment (equipment-id uint))
  (map-get? equipment { equipment-id: equipment-id }))

(define-read-only (get-maintenance-record (maintenance-id uint))
  (map-get? maintenance-records { maintenance-id: maintenance-id }))

(define-read-only (get-calibration-record (equipment-id uint) (calibration-date uint))
  (map-get? calibration-records { equipment-id: equipment-id, calibration-date: calibration-date }))

(define-read-only (get-technician (technician principal))
  (map-get? technicians { technician: technician }))

(define-read-only (get-maintenance-schedule (equipment-type (string-ascii 50)))
  (map-get? maintenance-schedules { equipment-type: equipment-type }))

(define-read-only (is-maintenance-due (equipment-id uint))
  (match (map-get? equipment { equipment-id: equipment-id })
    equipment-data (<= (get next-maintenance equipment-data) block-height)
    false))

(define-read-only (get-next-equipment-id)
  (var-get next-equipment-id))

(define-read-only (get-next-maintenance-id)
  (var-get next-maintenance-id))
