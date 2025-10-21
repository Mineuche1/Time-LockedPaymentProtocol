# Time-Locked Payment Protocol

A blockchain-based time-locked payment system that enables scheduled payments with automatic release conditions and dispute resolution capabilities.

## Features

- **Time-Locked Payments**: Schedule payments to unlock at specific block heights
- **Automatic Release**: Optional auto-claim functionality for recipients
- **Refund Capability**: Senders can refund payments before unlock time
- **Dispute Resolution**: Built-in dispute mechanism with evidence tracking
- **Protocol Pausing**: Emergency pause functionality for security
- **Payment History**: Track user payment statistics and history
- **Fee Management**: Configurable protocol fees with collection tracking

## Contract Functions

### Public Functions
- `create-time-locked-payment`: Create a new time-locked payment
- `lock-funds`: Lock funds for the payment
- `claim-payment`: Claim unlocked payment (recipient)
- `refund-payment`: Refund locked payment (sender)
- `initiate-payment-dispute`: Start a dispute
- `pause-protocol`: Emergency pause (admin)
- `resume-protocol`: Resume operations (admin)

### Read-Only Functions
- `get-payment`: Retrieve payment details
- `get-payment-dispute`: Retrieve dispute information
- `get-protocol-stats`: Get protocol statistics

## Security Considerations

- Time-based release prevents premature access
- Dispute window prevents unauthorized claims
- Protocol pausing enables emergency response
- All amounts validated against overflow limits
- Comprehensive error handling with specific error codes

## Deployment

Deploy to Stacks testnet or mainnet using Clarinet or similar tools.
