# Microgrid Performance Guarantee

## Overview

The Microgrid Performance Guarantee system is a decentralized smart contract platform built on the Stacks blockchain using Clarity. This system enables automated Service Level Agreement (SLA) enforcement for microgrid installations by integrating IoT device data and weather-based irradiance measurements to calculate uptime guarantees and automatically issue credits when performance thresholds are not met.

## Problem Statement

Traditional microgrid installations rely on manual verification of uptime metrics and subjective assessments of weather conditions when evaluating SLA compliance. This creates friction between operators and customers, leading to disputes, delayed credit processing, and lack of transparency. The system addresses these challenges by:

- **Automated Data Collection**: Direct integration with IoT devices and weather oracles
- **Transparent Verification**: Immutable on-chain proof of device performance
- **Instant Credit Disbursement**: Automated calculation and distribution of SLA credits
- **Objective Assessment**: Weather-normalized performance metrics

## Architecture

### System Components

The platform consists of three interconnected smart contracts:

#### 1. Irradiance Oracle (`irradiance-oracle.clar`)
Manages Global Horizontal Irradiance (GHI) and Direct Normal Irradiance (DNI) data from trusted weather data providers.

**Key Features:**
- Store and retrieve solar irradiance measurements
- Timestamp-based data verification
- Multi-source oracle support
- Historical data access for performance correlation

#### 2. IoT Uptime Proof (`iot-uptime-proof.clar`)
Processes signed attestations from IoT devices to create verifiable uptime records.

**Key Features:**
- Device registration and authentication
- Cryptographic signature verification
- Uptime log accumulation
- Tamper-proof device status tracking

#### 3. SLO Credit Engine (`slo-credit-engine.clar`)
Calculates Service Level Objective (SLO) compliance and automatically disburses credits when thresholds are missed.

**Key Features:**
- Configurable SLA parameters
- Weather-normalized uptime calculations
- Automated credit calculations
- Instant disbursement mechanism

## Use Cases

### Residential Solar + Battery Systems
Homeowners with solar+storage installations receive guaranteed uptime credits if their system doesn't meet expected performance levels (adjusted for local weather conditions).

### Commercial Microgrid Operators
Businesses operating critical infrastructure with microgrid backup systems can enforce uptime guarantees with their energy service providers.

### Community Solar Projects
Community solar programs can offer performance guarantees to subscribers, automatically issuing bill credits when generation falls below expected levels.

### Electric Vehicle Charging Networks
EV charging stations powered by microgrids can guarantee availability, automatically compensating users when stations are offline.

## Technical Stack

- **Blockchain**: Stacks (Bitcoin-secured smart contracts)
- **Language**: Clarity (decidable, non-Turing complete)
- **Development Framework**: Clarinet
- **Data Sources**: Weather APIs, IoT device attestations
- **Testing**: Vitest with Clarinet SDK

## Contract Interaction Flow

```
1. Weather Oracle Update
   └─> Irradiance data posted by authorized oracles
   
2. IoT Device Reporting
   └─> Devices submit signed uptime logs
   └─> Logs verified and stored on-chain
   
3. SLA Evaluation
   └─> Credit engine reads irradiance data
   └─> Credit engine reads uptime logs
   └─> Calculates weather-adjusted performance
   └─> Determines if SLA threshold met
   
4. Credit Disbursement (if SLA missed)
   └─> Calculate credit amount
   └─> Disburse to customer wallet
   └─> Emit event for accounting
```

## Data Models

### Irradiance Record
```clarity
{
  timestamp: uint,
  ghi: uint,        ;; Global Horizontal Irradiance (W/m²)
  dni: uint,        ;; Direct Normal Irradiance (W/m²)
  location: string,
  source: principal
}
```

### Uptime Log
```clarity
{
  device-id: string,
  timestamp: uint,
  status: bool,     ;; online/offline
  signature: buff,
  operator: principal
}
```

### SLA Agreement
```clarity
{
  customer: principal,
  threshold: uint,  ;; uptime percentage (e.g., 9900 = 99.00%)
  credit-rate: uint,
  active: bool
}
```

## Security Considerations

- **Oracle Trust**: Only authorized principals can submit irradiance data
- **Device Authentication**: IoT logs require valid cryptographic signatures
- **Credit Limits**: Maximum credit amounts enforced per period
- **Read-Only Queries**: Public functions for transparency without state changes
- **No Upgradability**: Immutable contracts ensure consistency

## Development Setup

### Prerequisites
- Clarinet CLI installed
- Node.js and npm
- Git

### Installation

```bash
# Clone the repository
git clone <repository-url>
cd Microgrid-Performance-Guarantee

# Install dependencies
npm install

# Check contract syntax
clarinet check

# Run tests
npm test
```

### Testing Contracts

```bash
# Syntax validation
clarinet check

# Run all tests
clarinet test

# Interactive console
clarinet console
```

## Deployment

Contracts are designed for deployment on:
- **Devnet**: Local development and testing
- **Testnet**: Integration testing with external services
- **Mainnet**: Production deployment

Configuration files for each network are located in the `settings/` directory.

## Future Enhancements

- **Multi-Asset Credits**: Support for various token types beyond STX
- **Geographic Zones**: Location-specific SLA parameters
- **Dynamic Pricing**: Credit rates adjusted based on market conditions
- **Dispute Resolution**: On-chain arbitration mechanism
- **Performance Analytics**: Historical trend analysis and reporting
- **Integration APIs**: RESTful endpoints for IoT device integration

## License

This project is open source and available for educational and commercial use.

## Contributing

Contributions are welcome! Please submit pull requests with:
- Clear descriptions of changes
- Updated tests for new functionality
- Documentation updates

## Contact & Support

For questions, issues, or collaboration opportunities, please open an issue on the GitHub repository.

---

**Built with Clarity on Stacks - Secured by Bitcoin**
