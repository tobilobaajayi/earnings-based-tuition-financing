;; Income Share Agreement (ISA) Management Smart Contract
;; Fund student education through ISAs, verify employment and salary data,
;; automate earnings-based payments, and manage investor returns

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-insufficient-funds (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-isa-not-active (err u105))
(define-constant err-payment-not-due (err u106))
(define-constant err-already-funded (err u107))
(define-constant err-invalid-terms (err u108))
(define-constant err-employment-unverified (err u109))
(define-constant err-payment-cap-exceeded (err u110))

;; Data Variables
(define-data-var next-isa-id uint u1)
(define-data-var next-payment-id uint u1)
(define-data-var platform-fee-rate uint u200) ;; 2% in basis points
(define-data-var minimum-income-threshold uint u30000) ;; $30,000 minimum income

;; Data Maps

;; ISA agreements with comprehensive terms
(define-map isa-agreements
  uint ;; isa-id
  {
    student: principal,
    investor: principal,
    funding-amount: uint,
    income-share-percentage: uint, ;; In basis points (e.g., 1000 = 10%)
    payment-term-months: uint,
    income-threshold: uint,
    payment-cap-multiplier: uint, ;; Cap as multiple of funding (e.g., 200 = 2.0x)
    total-paid: uint,
    status: (string-ascii 20), ;; "pending", "active", "completed", "defaulted"
    created-at: uint,
    funded-at: (optional uint),
    first-payment-due: (optional uint),
    last-payment-at: (optional uint)
  }
)

;; Student profiles and career information
(define-map student-profiles
  principal ;; student address
  {
    name: (string-utf8 100),
    education-program: (string-utf8 200),
    target-career: (string-utf8 100),
    graduation-date: uint,
    current-employment: (optional (string-utf8 100)),
    current-salary: (optional uint),
    employment-verified: bool,
    last-verification-date: (optional uint),
    total-isa-funding: uint
  }
)

;; Investor profiles and portfolio tracking
(define-map investor-profiles
  principal ;; investor address
  {
    name: (string-utf8 100),
    total-invested: uint,
    total-returns: uint,
    active-agreements: (list 20 uint),
    risk-tolerance: (string-ascii 10), ;; "low", "medium", "high"
    investment-focus: (string-utf8 100)
  }
)

;; Employment verification records
(define-map employment-records
  {student: principal, verification-id: uint}
  {
    employer: (string-utf8 100),
    job-title: (string-utf8 100),
    annual-salary: uint,
    employment-start: uint,
    verification-source: (string-ascii 50), ;; "linkedin", "payroll", "hr-system"
    verified-at: uint,
    verifier: principal
  }
)

;; Payment records for tracking ISA payments
(define-map payment-records
  uint ;; payment-id
  {
    isa-id: uint,
    student: principal,
    investor: principal,
    gross-income: uint,
    payment-amount: uint,
    payment-date: uint,
    employment-verified: bool,
    verification-hash: (optional (string-ascii 64))
  }
)

;; Student ISA portfolio tracking
(define-map student-isas
  principal
  (list 10 uint) ;; List of ISA IDs for each student
)

;; Career outcome tracking
(define-map career-outcomes
  principal ;; student
  {
    program-completed: bool,
    employment-status: (string-ascii 20), ;; "employed", "unemployed", "seeking"
    career-progression: (list 5 {title: (string-utf8 50), salary: uint, start-date: uint}),
    skill-certifications: (list 10 (string-utf8 50)),
    employer-ratings: uint, ;; Average rating from 1-10
    career-satisfaction: uint ;; Self-reported satisfaction 1-10
  }
)

;; Read-only functions

(define-read-only (get-isa-agreement (isa-id uint))
  (map-get? isa-agreements isa-id)
)

(define-read-only (get-student-profile (student principal))
  (map-get? student-profiles student)
)

(define-read-only (get-investor-profile (investor principal))
  (map-get? investor-profiles investor)
)

(define-read-only (get-employment-record (student principal) (verification-id uint))
  (map-get? employment-records {student: student, verification-id: verification-id})
)

(define-read-only (get-payment-record (payment-id uint))
  (map-get? payment-records payment-id)
)

(define-read-only (get-student-isas (student principal))
  (default-to (list) (map-get? student-isas student))
)

(define-read-only (get-career-outcomes (student principal))
  (map-get? career-outcomes student)
)

(define-read-only (calculate-monthly-payment (isa-id uint) (monthly-gross-income uint))
  (let (
    (isa (unwrap! (get-isa-agreement isa-id) (err err-not-found)))
    (income-share (get income-share-percentage isa))
    (income-threshold (get income-threshold isa))
    (payment-cap (get payment-cap-multiplier isa))
    (total-paid (get total-paid isa))
    (funding-amount (get funding-amount isa))
    (cap-amount (/ (* funding-amount payment-cap) u100))
  )
    (if (< monthly-gross-income income-threshold)
      (ok u0) ;; No payment if below threshold
      (let (
        (calculated-payment (/ (* monthly-gross-income income-share) u10000))
        (remaining-cap (- cap-amount total-paid))
      )
        (if (> calculated-payment remaining-cap)
          (ok remaining-cap) ;; Payment limited by cap
          (ok calculated-payment)
        )
      )
    )
  )
)

;; Public functions

;; Create a new ISA agreement
(define-public (create-isa-agreement
                 (student principal)
                 (funding-amount uint)
                 (income-share-percentage uint)
                 (payment-term-months uint)
                 (payment-cap-multiplier uint))
  (let (
    (isa-id (var-get next-isa-id))
    (income-threshold (var-get minimum-income-threshold))
  )
    (asserts! (> funding-amount u0) (err err-invalid-amount))
    (asserts! (and (>= income-share-percentage u200) (<= income-share-percentage u1700)) (err err-invalid-terms))
    (asserts! (and (>= payment-term-months u12) (<= payment-term-months u120)) (err err-invalid-terms))
    (asserts! (and (>= payment-cap-multiplier u150) (<= payment-cap-multiplier u300)) (err err-invalid-terms))
    
    (map-set isa-agreements isa-id {
      student: student,
      investor: tx-sender,
      funding-amount: funding-amount,
      income-share-percentage: income-share-percentage,
      payment-term-months: payment-term-months,
      income-threshold: income-threshold,
      payment-cap-multiplier: payment-cap-multiplier,
      total-paid: u0,
      status: "pending",
      created-at: burn-block-height,
      funded-at: none,
      first-payment-due: none,
      last-payment-at: none
    })
    
    ;; Update student ISAs list
    (let ((student-isa-list (get-student-isas student)))
      (map-set student-isas student 
        (unwrap! (as-max-len? (append student-isa-list isa-id) u10) (err err-insufficient-funds))))
    
    (var-set next-isa-id (+ isa-id u1))
    (ok isa-id)
  )
)

;; Fund an ISA agreement (investor deposits funds)
(define-public (fund-isa-agreement (isa-id uint))
  (let (
    (isa (unwrap! (get-isa-agreement isa-id) (err err-not-found)))
    (funding-amount (get funding-amount isa))
    (platform-fee (/ (* funding-amount (var-get platform-fee-rate)) u10000))
    (net-funding (- funding-amount platform-fee))
  )
    (asserts! (is-eq tx-sender (get investor isa)) (err err-unauthorized))
    (asserts! (is-eq (get status isa) "pending") (err err-already-funded))
    (asserts! (>= (stx-get-balance tx-sender) funding-amount) (err err-insufficient-funds))
    
    ;; Transfer funding from investor to contract
    (unwrap! (stx-transfer? funding-amount tx-sender (as-contract tx-sender)) (err err-insufficient-funds))
    
    ;; Transfer net funding to student
    (unwrap! (as-contract (stx-transfer? net-funding tx-sender (get student isa))) (err err-insufficient-funds))
    
    ;; Update ISA status and funding date
    (map-set isa-agreements isa-id 
      (merge isa {
        status: "active",
        funded-at: (some burn-block-height),
        first-payment-due: (some (+ burn-block-height u4320)) ;; ~30 days later
      }))
    
    (ok true)
  )
)

;; Update student employment and salary information
(define-public (update-employment-info
                 (student principal)
                 (employer (string-utf8 100))
                 (job-title (string-utf8 100))
                 (annual-salary uint)
                 (verification-source (string-ascii 50))
                 (verification-hash (string-ascii 64)))
  (let (
    (verification-id (var-get next-payment-id)) ;; Reusing counter for simplicity
    (current-profile (default-to 
      {name: u"", education-program: u"", target-career: u"", graduation-date: u0,
       current-employment: none, current-salary: none, employment-verified: false,
       last-verification-date: none, total-isa-funding: u0}
      (get-student-profile student)))
  )
    (asserts! (> annual-salary u0) (err err-invalid-amount))
    
    ;; Create employment verification record
    (map-set employment-records {student: student, verification-id: verification-id} {
      employer: employer,
      job-title: job-title,
      annual-salary: annual-salary,
      employment-start: burn-block-height,
      verification-source: verification-source,
      verified-at: burn-block-height,
      verifier: tx-sender
    })
    
    ;; Update student profile with employment info
    (map-set student-profiles student 
      (merge current-profile {
        current-employment: (some employer),
        current-salary: (some annual-salary),
        employment-verified: true,
        last-verification-date: (some burn-block-height)
      }))
    
    (ok verification-id)
  )
)

;; Process ISA payment based on student's income
(define-public (process-isa-payment (isa-id uint) (monthly-gross-income uint))
  (let (
    (isa (unwrap! (get-isa-agreement isa-id) (err err-not-found)))
    (payment-amount (unwrap! (calculate-monthly-payment isa-id monthly-gross-income) (err err-invalid-amount)))
    (payment-id (var-get next-payment-id))
    (student (get student isa))
    (investor (get investor isa))
  )
    (asserts! (is-eq tx-sender student) (err err-unauthorized))
    (asserts! (is-eq (get status isa) "active") (err err-isa-not-active))
    (asserts! (> payment-amount u0) (err err-payment-not-due))
    
    ;; Check if student has verified employment
    (let ((student-profile (unwrap! (get-student-profile student) (err err-employment-unverified))))
      (asserts! (get employment-verified student-profile) (err err-employment-unverified)))
    
    ;; Transfer payment from student to investor
    (unwrap! (stx-transfer? payment-amount tx-sender investor) (err err-insufficient-funds))
    
    ;; Record payment
    (map-set payment-records payment-id {
      isa-id: isa-id,
      student: student,
      investor: investor,
      gross-income: monthly-gross-income,
      payment-amount: payment-amount,
      payment-date: burn-block-height,
      employment-verified: true,
      verification-hash: none
    })
    
    ;; Update ISA total paid and last payment date
    (let ((new-total-paid (+ (get total-paid isa) payment-amount)))
      (map-set isa-agreements isa-id 
        (merge isa {
          total-paid: new-total-paid,
          last-payment-at: (some burn-block-height)
        }))
      
      ;; Check if payment cap reached or term completed
      (let (
        (cap-amount (/ (* (get funding-amount isa) (get payment-cap-multiplier isa)) u100))
        (months-elapsed (/ (- burn-block-height (unwrap-panic (get funded-at isa))) u4320))
      )
        (if (or (>= new-total-paid cap-amount) (>= months-elapsed (get payment-term-months isa)))
          (map-set isa-agreements isa-id (merge (unwrap-panic (get-isa-agreement isa-id)) {status: "completed"}))
          true)
      )
    )
    
    (var-set next-payment-id (+ payment-id u1))
    (ok payment-id)
  )
)

;; Create or update student profile
(define-public (create-student-profile
                 (name (string-utf8 100))
                 (education-program (string-utf8 200))
                 (target-career (string-utf8 100))
                 (graduation-date uint))
  (begin
    (map-set student-profiles tx-sender {
      name: name,
      education-program: education-program,
      target-career: target-career,
      graduation-date: graduation-date,
      current-employment: none,
      current-salary: none,
      employment-verified: false,
      last-verification-date: none,
      total-isa-funding: u0
    })
    (ok true)
  )
)

;; Create or update investor profile
(define-public (create-investor-profile
                 (name (string-utf8 100))
                 (risk-tolerance (string-ascii 10))
                 (investment-focus (string-utf8 100)))
  (begin
    (map-set investor-profiles tx-sender {
      name: name,
      total-invested: u0,
      total-returns: u0,
      active-agreements: (list),
      risk-tolerance: risk-tolerance,
      investment-focus: investment-focus
    })
    (ok true)
  )
)

;; Update career outcomes for tracking success
(define-public (update-career-outcomes
                 (program-completed bool)
                 (employment-status (string-ascii 20))
                 (employer-ratings uint)
                 (career-satisfaction uint))
  (let (
    (current-outcomes (default-to
      {program-completed: false, employment-status: "seeking", career-progression: (list),
       skill-certifications: (list), employer-ratings: u0, career-satisfaction: u0}
      (get-career-outcomes tx-sender)))
  )
    (map-set career-outcomes tx-sender 
      (merge current-outcomes {
        program-completed: program-completed,
        employment-status: employment-status,
        employer-ratings: employer-ratings,
        career-satisfaction: career-satisfaction
      }))
    (ok true)
  )
)

;; Admin function to set platform parameters
(define-public (set-platform-fee (new-fee-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
    (asserts! (<= new-fee-rate u500) (err err-invalid-amount)) ;; Max 5%
    (var-set platform-fee-rate new-fee-rate)
    (ok true)
  )
)

(define-public (set-minimum-income-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) (err err-owner-only))
    (var-set minimum-income-threshold new-threshold)
    (ok true)
  )
)

;; title: isa-manager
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

