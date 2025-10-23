# Decentralized Environmental Data Validation System Contract

A blockchain-based platform for crowdsourced environmental monitoring with economic incentives. This smart contract enables contributors to submit environmental sensor readings, validators to verify data accuracy, and rewards participants for maintaining data quality.

## Overview

This Clarity smart contract implements a decentralized system for collecting and validating environmental data from monitoring devices. Contributors stake tokens to submit sensor readings, independent validators verify the accuracy of submissions, and verified data earns rewards for contributors.

## Key Features

### Data Submission System
- Staking mechanism requiring contributors to lock tokens as collateral for data quality
- Single device initialization and data recording
- Batch submission system supporting up to 10 device readings in one transaction
- Duplicate submission prevention at the block level

### Validation System
- Crowdsourced validation requiring 3 approvals for data verification
- Weighted validation based on validator reputation tiers
- Protection against self-validation
- Reputation-based access control with minimum threshold requirements

### Reputation Management
- Four-tier validator system: Standard, Advanced, Expert, and Elite
- Dynamic reputation scoring based on validation accuracy
- Reputation increases for correct validations and decreases for incorrect ones
- Validation weight multipliers based on tier level

### Economic Incentives
- Stake return plus bonus rewards for validated submissions
- Penalty mechanism for rejected submissions with partial stake forfeiture
- Configurable reward pool managed by contract administrator

## Technical Specifications

### Constants

#### Economic Parameters
- Required Stake Amount: 500 tokens per submission
- Reward Pool Ceiling: 1,000,000 tokens maximum
- Maximum Batch Size: 10 devices per transaction
- Reputation Threshold: 50 points minimum to validate

#### Reputation Scores
- Initial Reputation Score: 100 points
- Reputation Increase (Correct): 10 points
- Reputation Decrease (Incorrect): 15 points

#### Validator Tiers
- Standard: 0-149 reputation (1x validation weight)
- Advanced: 150-299 reputation (1x validation weight)
- Expert: 300-499 reputation (2x validation weight)
- Elite: 500+ reputation (3x validation weight)

### Error Codes

- ERR-UNAUTHORIZED-ACCESS (100): Caller lacks permission for the operation
- ERR-INVALID-DATA-FORMAT (101): Data format does not meet requirements
- ERR-INSUFFICIENT-STAKE-BALANCE (102): Insufficient balance to cover required stake
- ERR-DUPLICATE-SUBMISSION (103): Data already submitted for this device and block
- ERR-INVALID-PARAMETERS (104): Invalid parameter values provided
- ERR-BATCH-SIZE-EXCEEDED (105): Batch submission exceeds maximum allowed size
- ERR-REPUTATION-TOO-LOW (106): Validator reputation below minimum threshold

## Data Structures

### Environmental Readings Map
Stores sensor readings with validation status and stake information.

Key: `{ device-identifier: uint, submission-time: uint }`

Value:
- measurement-value: String containing the sensor reading (max 256 characters)
- submitting-address: Principal address of the contributor
- locked-stake: Amount of tokens staked for this submission
- validation-status: Boolean indicating if data has been validated

### Validation Records Map
Tracks the validation progress for each submission.

Key: `{ device-identifier: uint, submission-time: uint }`

Value:
- validator-count: Number of validation approvals received
- is-validated: Boolean indicating if validation threshold has been met

### Validator Reputation Map
Maintains reputation scores and performance statistics for validators.

Key: `{ validator-address: principal }`

Value:
- reputation-score: Current reputation points
- total-validations: Total number of validations performed
- correct-validations: Number of correct validations
- validator-tier: Current tier classification (Standard, Advanced, Expert, Elite)

### Batch Submissions Map
Records information about batch submission operations.

Key: `{ batch-identifier: uint, submitter: principal }`

Value:
- device-count: Number of devices in the batch
- total-stake-locked: Total amount of tokens locked for the batch
- submission-timestamp: Block height when batch was submitted
- batch-verified: Boolean indicating if the entire batch has been validated

## Public Functions

### initialize-monitoring-device
Initializes a new environmental monitoring device in the system.

Parameters:
- device-id (uint): Unique identifier for the device (1-10000)
- baseline-measurement (string-utf8 256): Initial sensor reading

Requirements:
- Valid device identifier within range
- Measurement data meets format requirements
- Sufficient balance to cover required stake

Returns: `(ok true)` on success

### record-environmental-data
Records a new environmental measurement from a monitoring device.

Parameters:
- device-id (uint): Device identifier
- measurement (string-utf8 256): Sensor reading data

Requirements:
- Valid device identifier and measurement format
- No duplicate submission at the same block height
- Sufficient balance for stake

Returns: `(ok true)` on success

### record-batch-environmental-data
Submits multiple sensor readings in a single transaction for efficiency.

Parameters:
- device-ids (list 10 uint): List of device identifiers
- measurements (list 10 (string-utf8 256)): Corresponding sensor readings

Requirements:
- Batch size between 1 and 10 devices
- Lists must be equal length
- All device IDs must be valid
- Sufficient balance to cover total stake

Returns: `(ok true)` on success

### register-as-validator
Registers a user as a validator in the reputation system.

Requirements:
- User must not already be registered

Initializes validator with:
- reputation-score: 100
- total-validations: 0
- correct-validations: 0
- validator-tier: "standard"

Returns: `(ok true)` on success

### validate-with-reputation
Validates environmental data with reputation-weighted voting power.

Parameters:
- device-id (uint): Device identifier
- submission-block (uint): Block height when data was submitted
- approval-status (bool): True to approve, false to reject

Requirements:
- Valid device identifier and submission block
- Validator cannot validate their own submissions
- Validator must have minimum reputation threshold (50 points)

Effects:
- Updates validation count with weighted score
- Adjusts validator reputation based on outcome
- Triggers rewards or penalties when validation threshold is met

Returns: `(ok true)` on success

### validate-environmental-data
Basic validation function without reputation weighting (legacy support).

Parameters:
- device-id (uint): Device identifier
- submission-block (uint): Block height when data was submitted
- approval-status (bool): True to approve, false to reject

Requirements:
- Valid parameters
- Cannot validate own submissions
- 3 approvals required for validation

Returns: `(ok true)` on success

### fund-reward-pool
Adds funds to the reward pool for incentivizing quality data submissions.

Parameters:
- funding-amount (uint): Amount of tokens to add to the pool

Requirements:
- Caller must be contract administrator
- Funding amount must be positive and within ceiling limit

Returns: `(ok true)` on success

## Read-Only Functions

### query-validation-status
Checks if a specific data submission has been validated.

Parameters:
- device-id (uint): Device identifier
- submission-block (uint): Block height of submission

Returns: Boolean indicating validation status

### get-validator-reputation
Retrieves comprehensive reputation data for a validator.

Parameters:
- validator (principal): Validator address

Returns: Optional tuple containing reputation data or none if not registered

### get-batch-details
Retrieves metadata about a specific batch submission.

Parameters:
- batch-id (uint): Batch identifier
- submitter (principal): Address of batch submitter

Returns: Optional tuple containing batch details or none if not found

### calculate-validator-accuracy
Calculates a validator's accuracy percentage.

Parameters:
- validator (principal): Validator address

Returns: Optional percentage (0-100) or none if validator not registered

## Usage Examples

### Submitting Environmental Data

```clarity
;; Initialize a new monitoring device
(contract-call? .environmental-data initialize-monitoring-device u101 u"Temperature: 22.5C")

;; Record a new measurement
(contract-call? .environmental-data record-environmental-data u101 u"Temperature: 23.1C")
```

### Batch Submission

```clarity
;; Submit data from multiple devices at once
(contract-call? .environmental-data record-batch-environmental-data 
  (list u101 u102 u103)
  (list u"Temperature: 23.1C" u"Humidity: 65%" u"Air Quality: Good")
)
```

### Validator Registration and Validation

```clarity
;; Register as a validator
(contract-call? .environmental-data register-as-validator)

;; Validate submitted data with reputation weight
(contract-call? .environmental-data validate-with-reputation u101 u12345 true)
```

### Checking Status

```clarity
;; Check if data has been validated
(contract-call? .environmental-data query-validation-status u101 u12345)

;; Get validator reputation
(contract-call? .environmental-data get-validator-reputation 'SP...)

;; Calculate validator accuracy
(contract-call? .environmental-data calculate-validator-accuracy 'SP...)
```

## Validation Process Flow

1. Contributor submits environmental data with required stake
2. Data enters validation pipeline with initial validator count of 0
3. Independent validators review and approve/reject the submission
4. Each validation is weighted by the validator's reputation tier
5. When weighted count reaches 3 or more approvals:
   - Data is marked as validated
   - Contributor receives stake back plus reward bonus
   - Validators earn reputation increase
6. If rejected by validators:
   - Partial stake (50%) is forfeited to contract administrator
   - Rejecting validator's reputation decreases

## Security Considerations

### Anti-Gaming Mechanisms
- Contributors cannot validate their own submissions
- Reputation threshold prevents low-quality validators
- Stake requirement ensures contributors have skin in the game
- Duplicate submission prevention at block level

### Economic Security
- Stake forfeiture penalties for rejected submissions
- Reputation loss for incorrect validations
- Weighted voting prevents single-validator manipulation
- Reward pool ceiling prevents excessive inflation

### Access Control
- Administrator-only functions for reward pool management
- Reputation-gated validation participation
- Device ID range validation

## Administrative Operations

Only the contract administrator (deployer) can:
- Fund the reward pool using `fund-reward-pool`
- Receive forfeited stakes from rejected submissions