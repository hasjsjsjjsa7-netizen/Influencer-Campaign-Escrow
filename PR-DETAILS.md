## Overview

This PR introduces the core smart contract infrastructure for the Influencer Campaign Escrow system, enabling trustless payment automation for influencer marketing campaigns.

## Changes

### Campaign Manager Contract (`campaign-manager.clar`)

Implements comprehensive campaign lifecycle management with the following capabilities:

**Core Features:**
- **Campaign Creation**: Brands can create campaigns by locking STX tokens in escrow, specifying influencer, target metrics, and deadlines
- **Fund Escrow**: Automated locking of brand funds in the contract until campaign completion or cancellation
- **Status Management**: Tracks campaigns through multiple states (pending, active, completed, cancelled, failed)
- **Campaign Cancellation**: Brands can cancel active campaigns before deadline and receive refunds
- **Completion Flow**: Contract owner can mark campaigns as complete, triggering automatic influencer payments
- **Failure Handling**: Expired campaigns can be marked as failed, returning funds to brands

**Data Structures:**
- Campaign records with brand, influencer, amount, status, metrics, and timestamps
- Locked fund tracking per campaign
- User campaign indexing for easy lookup
- Campaign count tracking

**Functions:**
- `create-campaign`: Create new campaign with escrow
- `cancel-campaign`: Cancel and refund before deadline
- `complete-campaign`: Complete campaign and pay influencer
- `fail-campaign`: Mark expired campaign as failed and refund
- `update-campaign-status`: Admin function to modify status
- Multiple read-only functions for data retrieval

### Metrics Validator Contract (`metrics-validator.clar`)

Provides oracle-based verification system with fraud prevention:

**Core Features:**
- **Oracle Authorization**: Admin control over authorized data providers
- **Metric Submission**: Oracles submit engagement data for campaigns
- **Multi-Oracle Consensus**: Configurable minimum confirmations required
- **Campaign Validation**: Verify if submitted metrics meet target requirements
- **Fraud Reporting**: Community-driven fraud detection system
- **Fraud Resolution**: Admin review and resolution of fraud reports
- **Validation History**: Immutable record of all validations

**Data Structures:**
- Authorized oracle registry with timestamps
- Campaign validation records with status and confirmations
- Individual oracle submissions per campaign
- Complete validation history log
- Fraud report tracking

**Functions:**
- `authorize-oracle` / `revoke-oracle`: Manage authorized data providers
- `submit-metrics`: Oracles submit campaign performance data
- `validate-campaign`: Verify metrics against target values
- `mark-validation-complete`: Finalize successful validations
- `report-fraud`: Submit fraud allegations
- `resolve-fraud-report`: Admin review of fraud claims
- `set-min-confirmations`: Configure consensus requirements

## Technical Details

**Line Count:**
- `campaign-manager.clar`: 253 lines
- `metrics-validator.clar`: 322 lines
- Total: 575 lines of production Clarity code

**Security Features:**
- Owner-only administrative functions
- Authorization checks on all state-changing operations
- Escrow pattern prevents fund manipulation
- Multi-oracle consensus reduces single point of failure
- Fraud reporting system for community oversight
- Immutable audit trail through validation history

**Error Handling:**
- Comprehensive error codes for all failure scenarios
- Input validation on all public functions
- Status verification before state transitions
- Authorization guards on sensitive operations

## Testing

All contracts pass Clarity syntax validation:
```
clarinet check
✔ 2 contracts checked
```

Test scaffolds have been generated for both contracts.

## Configuration

Updated `Clarinet.toml` to include both contracts in the project configuration.

## Next Steps

- Implement comprehensive TypeScript test suites
- Add integration tests between contracts
- Deploy to testnet for validation
- Integrate with oracle data providers
- Build frontend interface

## Notes

- No cross-contract calls implemented (as per requirements)
- No trait usage (standalone contracts)
- Clean Clarity syntax throughout
- Simple, focused implementation
- Ready for further development and testing
