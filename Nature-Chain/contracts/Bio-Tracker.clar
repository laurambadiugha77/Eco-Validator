;; Decentralized Environmental Data Validation System Smart Contract
;; A blockchain-based platform for crowdsourced environmental monitoring with economic incentives
;; Contributors stake tokens to submit sensor readings, validators verify accuracy, and verified data earns rewards

(define-constant contract-administrator tx-sender)

;; Error codes for various failure conditions
(define-constant ERR-UNAUTHORIZED-ACCESS (err u100))
(define-constant ERR-INVALID-DATA-FORMAT (err u101))
(define-constant ERR-INSUFFICIENT-STAKE-BALANCE (err u102))
(define-constant ERR-DUPLICATE-SUBMISSION (err u103))
(define-constant ERR-INVALID-PARAMETERS (err u104))
(define-constant ERR-BATCH-SIZE-EXCEEDED (err u105))
(define-constant ERR-REPUTATION-TOO-LOW (err u106))

;; Economic parameters for the validation system
(define-constant required-stake-amount u500)
(define-constant maximum-data-field-length u256)
(define-constant reward-pool-ceiling u1000000)
(define-constant maximum-batch-size u10)
(define-constant reputation-threshold u50)

;; Reputation score constants for validator quality tracking
(define-constant reputation-increase-correct u10)
(define-constant reputation-decrease-incorrect u15)
(define-constant initial-reputation-score u100)

;; Global reward pool available for distribution to verified contributors
(define-data-var available-reward-pool uint u10000)

;; Primary storage for environmental sensor readings and metadata
(define-map environmental-readings 
  { 
    device-identifier: uint, 
    submission-time: uint 
  }
  {
    measurement-value: (string-utf8 256),
    submitting-address: principal,
    locked-stake: uint,
    validation-status: bool
  }
)

;; Tracking structure for the validation process of each data submission
(define-map validation-records
  {
    device-identifier: uint,
    submission-time: uint
  }
  {
    validator-count: uint,
    is-validated: bool
  }
)

;; Reputation system for validators to weight their validation power
;; Tracks historical accuracy and gives more weight to reliable validators
(define-map validator-reputation
  { validator-address: principal }
  {
    reputation-score: uint,
    total-validations: uint,
    correct-validations: uint,
    validator-tier: (string-ascii 20)
  }
)

;; Batch submission tracking for efficient multi-device data recording
;; Allows monitoring multiple sensors in a single transaction
(define-map batch-submissions
  {
    batch-identifier: uint,
    submitter: principal
  }
  {
    device-count: uint,
    total-stake-locked: uint,
    submission-timestamp: uint,
    batch-verified: bool
  }
)

;; Counter for generating unique batch identifiers
(define-data-var next-batch-id uint u1)

;; Validates that the sensor identifier falls within acceptable range
(define-private (check-valid-device-id (device-id uint))
  (and (> device-id u0) (<= device-id u10000))
)

;; Ensures measurement data meets length requirements
(define-private (check-valid-measurement (measurement (string-utf8 256)))
  (and 
    (> (len measurement) u0) 
    (<= (len measurement) maximum-data-field-length)
  )
)

;; Calculates the validator tier based on reputation score
(define-private (calculate-validator-tier (reputation uint))
  (if (>= reputation u500)
    "elite"
    (if (>= reputation u300)
      "expert"
      (if (>= reputation u150)
        "advanced"
        "standard"
      )
    )
  )
)

;; Determines validation weight multiplier based on validator reputation
(define-private (get-validation-weight (validator principal))
  (match (map-get? validator-reputation { validator-address: validator })
    reputation-data
      (if (>= (get reputation-score reputation-data) u500)
        u3
        (if (>= (get reputation-score reputation-data) u300)
          u2
          u1
        )
      )
    u1
  )
)

;; Initializes a new environmental monitoring device in the system
;; Requires the contributor to lock stake as collateral for data quality
(define-public (initialize-monitoring-device 
  (device-id uint)
  (baseline-measurement (string-utf8 256))
)
  (begin
    ;; Verify device identifier is within valid range
    (asserts! (check-valid-device-id device-id) ERR-INVALID-PARAMETERS)
    ;; Verify measurement data meets format requirements
    (asserts! (check-valid-measurement baseline-measurement) ERR-INVALID-PARAMETERS)
    ;; Ensure contributor has sufficient balance for stake
    (asserts! (> (stx-get-balance tx-sender) required-stake-amount) ERR-INSUFFICIENT-STAKE-BALANCE)
    
    ;; Record the initial device reading with metadata
    (map-set environmental-readings 
      { device-identifier: device-id, submission-time: block-height }
      {
        measurement-value: baseline-measurement,
        submitting-address: tx-sender,
        locked-stake: required-stake-amount,
        validation-status: false
      }
    )
    
    ;; Transfer stake from contributor to contract custody
    (try! (stx-transfer? required-stake-amount tx-sender (as-contract tx-sender)))
    
    (ok true)
  )
)

;; Records a new environmental measurement from a monitoring device
;; Each submission requires stake and enters the validation pipeline
(define-public (record-environmental-data
  (device-id uint)
  (measurement (string-utf8 256))
)
  (let 
    (
      (current-block block-height)
      (existing-submission 
        (map-get? environmental-readings 
          { device-identifier: device-id, submission-time: current-block }
        )
    ))
    
    ;; Validate device identifier format
    (asserts! (check-valid-device-id device-id) ERR-INVALID-PARAMETERS)
    ;; Validate measurement data format
    (asserts! (check-valid-measurement measurement) ERR-INVALID-PARAMETERS)
    ;; Prevent duplicate submissions at the same block height
    (asserts! (is-none existing-submission) ERR-DUPLICATE-SUBMISSION)
    ;; Verify contributor has sufficient funds for stake
    (asserts! (> (stx-get-balance tx-sender) required-stake-amount) ERR-INSUFFICIENT-STAKE-BALANCE)
    
    ;; Store the environmental measurement with full context
    (map-set environmental-readings 
      { device-identifier: device-id, submission-time: current-block }
      {
        measurement-value: measurement,
        submitting-address: tx-sender,
        locked-stake: required-stake-amount,
        validation-status: false
      }
    )
    
    ;; Set up initial validation tracking for this submission
    (map-set validation-records
      { device-identifier: device-id, submission-time: current-block }
      {
        validator-count: u0,
        is-validated: false
      }
    )
    
    ;; Lock the contributor's stake in the contract
    (try! (stx-transfer? required-stake-amount tx-sender (as-contract tx-sender)))
    
    (ok true)
  )
)

;; Batch submission system for recording multiple sensor readings efficiently
;; Reduces transaction costs and enables large-scale environmental monitoring networks
;; Contributors can submit up to 10 device readings in a single transaction
(define-public (record-batch-environmental-data
  (device-ids (list 10 uint))
  (measurements (list 10 (string-utf8 256)))
)
  (let
    (
      (batch-id (var-get next-batch-id))
      (device-count (len device-ids))
      (total-stake (* device-count required-stake-amount))
      (current-block block-height)
    )
    
    ;; Validate batch size is within limits
    (asserts! (and (> device-count u0) (<= device-count maximum-batch-size)) ERR-BATCH-SIZE-EXCEEDED)
    ;; Ensure lists are same length
    (asserts! (is-eq device-count (len measurements)) ERR-INVALID-PARAMETERS)
    ;; Verify contributor has sufficient balance for all stakes
    (asserts! (>= (stx-get-balance tx-sender) total-stake) ERR-INSUFFICIENT-STAKE-BALANCE)
    
    ;; Store batch metadata for tracking
    (map-set batch-submissions
      { batch-identifier: batch-id, submitter: tx-sender }
      {
        device-count: device-count,
        total-stake-locked: total-stake,
        submission-timestamp: current-block,
        batch-verified: false
      }
    )
    
    ;; Process each device-measurement pair in the batch
    (try! (fold process-batch-item 
      (map create-batch-pair device-ids measurements)
      (ok current-block)
    ))
    
    ;; Lock the total stake amount for all submissions
    (try! (stx-transfer? total-stake tx-sender (as-contract tx-sender)))
    
    ;; Increment batch counter for next submission
    (var-set next-batch-id (+ batch-id u1))
    
    (ok batch-id)
  )
)

;; Helper function to create device-measurement pairs for batch processing
(define-private (create-batch-pair (device-id uint) (measurement (string-utf8 256)))
  { device: device-id, data: measurement }
)

;; Helper function to process individual items within a batch submission
(define-private (process-batch-item 
  (item { device: uint, data: (string-utf8 256) })
  (previous-result (response uint uint))
)
  (let
    (
      (current-block (try! previous-result))
      (device-id (get device item))
      (measurement (get data item))
    )
    
    ;; Validate each device and measurement in the batch
    (asserts! (check-valid-device-id device-id) ERR-INVALID-PARAMETERS)
    (asserts! (check-valid-measurement measurement) ERR-INVALID-PARAMETERS)
    
    ;; Store each environmental reading
    (map-set environmental-readings 
      { device-identifier: device-id, submission-time: current-block }
      {
        measurement-value: measurement,
        submitting-address: tx-sender,
        locked-stake: required-stake-amount,
        validation-status: false
      }
    )
    
    ;; Initialize validation tracking for each reading
    (map-set validation-records
      { device-identifier: device-id, submission-time: current-block }
      {
        validator-count: u0,
        is-validated: false
      }
    )
    
    (ok current-block)
  )
)

;; Enhanced validation with reputation-based weighting system
;; Validators with higher reputation scores have greater influence on validation outcomes
;; Correct validations increase reputation, incorrect validations decrease it
;; This creates a self-regulating system that rewards accuracy and punishes bad actors
(define-public (validate-with-reputation
  (device-id uint)
  (submission-block uint)
  (approval-status bool)
)
  (let 
    (
      (current-validation-state 
        (unwrap! 
          (map-get? validation-records 
            { device-identifier: device-id, submission-time: submission-block }
          )
          ERR-INVALID-DATA-FORMAT
        )
      )
      (reading-record 
        (unwrap! 
          (map-get? environmental-readings 
            { device-identifier: device-id, submission-time: submission-block }
          )
          ERR-INVALID-DATA-FORMAT
        )
      )
      (validator-data
        (default-to
          {
            reputation-score: initial-reputation-score,
            total-validations: u0,
            correct-validations: u0,
            validator-tier: "standard"
          }
          (map-get? validator-reputation { validator-address: tx-sender })
        )
      )
      (validation-weight (get-validation-weight tx-sender))
      (weighted-count (+ (get validator-count current-validation-state) validation-weight))
    )
    
    ;; Validate device identifier format
    (asserts! (check-valid-device-id device-id) ERR-INVALID-PARAMETERS)
    ;; Ensure submission block is valid
    (asserts! (> submission-block u0) ERR-INVALID-PARAMETERS)
    ;; Prevent original contributor from validating their own submission
    (asserts! 
      (not (is-eq tx-sender (get submitting-address reading-record))) 
      ERR-UNAUTHORIZED-ACCESS
    )
    ;; Require minimum reputation to participate in validation
    (asserts! 
      (>= (get reputation-score validator-data) reputation-threshold)
      ERR-REPUTATION-TOO-LOW
    )
    
    ;; Update validation count with weighted score
    (map-set validation-records
      { device-identifier: device-id, submission-time: submission-block }
      {
        validator-count: weighted-count,
        is-validated: (if approval-status 
                    (>= weighted-count u3)
                    false)
      }
    )
    
    ;; Update validator reputation based on validation outcome
    (map-set validator-reputation
      { validator-address: tx-sender }
      (merge validator-data
        {
          total-validations: (+ (get total-validations validator-data) u1),
          correct-validations: (if approval-status 
            (+ (get correct-validations validator-data) u1)
            (get correct-validations validator-data)
          ),
          reputation-score: (if approval-status
            (+ (get reputation-score validator-data) reputation-increase-correct)
            (if (> (get reputation-score validator-data) reputation-decrease-incorrect)
              (- (get reputation-score validator-data) reputation-decrease-incorrect)
              u0
            )
          ),
          validator-tier: (calculate-validator-tier
            (if approval-status
              (+ (get reputation-score validator-data) reputation-increase-correct)
              (if (> (get reputation-score validator-data) reputation-decrease-incorrect)
                (- (get reputation-score validator-data) reputation-decrease-incorrect)
                u0
              )
            )
          )
        }
      )
    )
    
    ;; Process validation outcome with appropriate rewards or penalties
    (if 
      (and approval-status (>= weighted-count u3))
      (begin
        ;; Mark the environmental reading as officially validated
        (map-set environmental-readings 
          { device-identifier: device-id, submission-time: submission-block }
          (merge reading-record { validation-status: true })
        )
        
        ;; Return stake plus bonus reward to successful contributor
        (try! 
          (as-contract 
            (stx-transfer? 
              (+ required-stake-amount (/ (var-get available-reward-pool) u10)) 
              tx-sender 
              (get submitting-address reading-record)
            )
          )
        )
      )
      ;; Handle rejected submissions with penalty mechanism
      (if (not approval-status)
        (try! 
          (as-contract 
            (stx-transfer? 
              (/ required-stake-amount u2) 
              tx-sender 
              contract-administrator
            )
          )
        )
        true
      )
    )
    
    (ok true)
  )
)

;; Allows independent validators to verify or reject submitted environmental data
;; Successful validation (3+ approvals) triggers reward distribution
;; Rejection results in partial stake forfeiture as penalty
(define-public (validate-environmental-data
  (device-id uint)
  (submission-block uint)
  (approval-status bool)
)
  (let 
    (
      (current-validation-state 
        (unwrap! 
          (map-get? validation-records 
            { device-identifier: device-id, submission-time: submission-block }
          )
          ERR-INVALID-DATA-FORMAT
        )
      )
      (reading-record 
        (unwrap! 
          (map-get? environmental-readings 
            { device-identifier: device-id, submission-time: submission-block }
          )
          ERR-INVALID-DATA-FORMAT
        )
      )
    )
    
    ;; Validate device identifier format
    (asserts! (check-valid-device-id device-id) ERR-INVALID-PARAMETERS)
    ;; Ensure submission block is valid
    (asserts! (> submission-block u0) ERR-INVALID-PARAMETERS)
    ;; Prevent original contributor from validating their own submission
    (asserts! 
      (not (is-eq tx-sender (get submitting-address reading-record))) 
      ERR-UNAUTHORIZED-ACCESS
    )
    
    ;; Increment validation counter and check if threshold reached
    (map-set validation-records
      { device-identifier: device-id, submission-time: submission-block }
      {
        validator-count: (+ (get validator-count current-validation-state) u1),
        is-validated: (if approval-status 
                    (>= (+ (get validator-count current-validation-state) u1) u3)
                    false)
      }
    )
    
    ;; Process validation outcome with appropriate rewards or penalties
    (if 
      (and approval-status (>= (+ (get validator-count current-validation-state) u1) u3))
      (begin
        ;; Mark the environmental reading as officially validated
        (map-set environmental-readings 
          { device-identifier: device-id, submission-time: submission-block }
          (merge reading-record { validation-status: true })
        )
        
        ;; Return stake plus bonus reward to successful contributor
        (try! 
          (as-contract 
            (stx-transfer? 
              (+ required-stake-amount (/ (var-get available-reward-pool) u10)) 
              tx-sender 
              (get submitting-address reading-record)
            )
          )
        )
      )
      ;; Handle rejected submissions with penalty mechanism
      (if (not approval-status)
        (try! 
          (as-contract 
            (stx-transfer? 
              (/ required-stake-amount u2) 
              tx-sender 
              contract-administrator
            )
          )
        )
        true
      )
    )
    
    (ok true)
  )
)

;; Administrative function to increase the reward pool for incentivizing quality data
;; Only the contract administrator can add funds to the reward pool
(define-public (fund-reward-pool (funding-amount uint))
  (begin
    ;; Restrict access to contract administrator only
    (asserts! (is-eq tx-sender contract-administrator) ERR-UNAUTHORIZED-ACCESS)
    ;; Validate funding amount is within acceptable limits
    (asserts! (and (> funding-amount u0) (<= funding-amount reward-pool-ceiling)) ERR-INVALID-PARAMETERS)
    
    ;; Add the funding to the available reward pool
    (var-set available-reward-pool (+ (var-get available-reward-pool) funding-amount))
    (ok true)
  )
)

;; Public read function to check if a specific data submission has been validated
;; Returns true if the submission has achieved validation consensus
(define-read-only (query-validation-status (device-id uint) (submission-block uint))
  (match 
    (map-get? validation-records { device-identifier: device-id, submission-time: submission-block })
    validation-entry (get is-validated validation-entry)
    false
  )
)

;; Read-only function to retrieve validator reputation and performance statistics
;; Returns comprehensive reputation data including tier, accuracy, and validation history
(define-read-only (get-validator-reputation (validator principal))
  (map-get? validator-reputation { validator-address: validator })
)

;; Read-only function to check batch submission details and status
;; Returns metadata about a specific batch including device count and verification status
(define-read-only (get-batch-details (batch-id uint) (submitter principal))
  (map-get? batch-submissions { batch-identifier: batch-id, submitter: submitter })
)

;; Read-only function to calculate a validator's accuracy percentage
;; Returns the percentage of correct validations from total validations performed
(define-read-only (calculate-validator-accuracy (validator principal))
  (match (map-get? validator-reputation { validator-address: validator })
    reputation-data
      (if (> (get total-validations reputation-data) u0)
        (some (/ (* (get correct-validations reputation-data) u100) (get total-validations reputation-data)))
        (some u0)
      )
    none
  )
)