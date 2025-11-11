# Urban Heat Island Relief Index

A parametric blockchain-based system for monitoring urban heat islands and providing automated relief funding during severe heat events.

## Overview

The Urban Heat Island Relief Index (UHIRI) is a decentralized infrastructure that ties city thermal coverage to nighttime heat island intensity and duration. The system automatically triggers financial relief to fund cooling centers and heat mitigation programs when populations face dangerous consecutive nights of extreme heat.

## Problem Statement

Urban areas experience significantly higher temperatures than surrounding rural regions due to:
- Dense concentration of heat-absorbing surfaces (concrete, asphalt)
- Reduced vegetation and natural cooling
- Heat emissions from buildings, vehicles, and industrial activity

These Urban Heat Islands (UHI) create severe health risks, particularly during consecutive hot nights when buildings cannot cool down and vulnerable populations have no respite.

## System Architecture

The UHIRI system consists of three interconnected smart contracts:

### 1. UHI Oracle (`uhi-oracle.clar`)
Derives Urban Heat Island metrics from multiple data sources:
- Thermal infrared satellite imagery
- Ground-based weather station data
- Climate reanalysis models

**Key Functions:**
- Data ingestion from authorized sources
- Heat intensity calculation and validation
- Historical data storage and trend analysis

### 2. Nocturnal Heat Burden (`nocturnal-heat-burden.clar`)
Computes and tracks the cumulative impact of extreme nighttime heat:
- Monitors consecutive nights above wet-bulb temperature thresholds
- Tracks population exposure levels
- Calculates heat burden scores by geographic zone

**Key Metrics:**
- Wet-bulb temperature thresholds (typically 26-28°C)
- Consecutive night counting algorithms
- Population-weighted exposure calculations

### 3. Resilience Payouts (`resilience-payouts.clar`)
Automated financial distribution system:
- Triggers payouts based on heat burden thresholds
- Distributes funds per capita to affected jurisdictions
- Provides transparent funding for cooling centers and relief programs

**Payout Triggers:**
- Consecutive hot nights exceeding thresholds
- Population exposure levels
- Geographic zone severity ratings

## Use Cases

- **Municipal Planning**: Real-time heat monitoring for urban planners
- **Public Health**: Early warning systems for heat-related health emergencies
- **Insurance**: Parametric coverage for heat-related infrastructure stress
- **Community Relief**: Automated funding for cooling centers during heat waves
- **Climate Adaptation**: Data-driven investment in heat mitigation infrastructure

## Technical Stack

- **Blockchain**: Stacks (Bitcoin Layer 2)
- **Smart Contracts**: Clarity language
- **Data Sources**: Satellite thermal IR, weather stations, climate models
- **Development**: Clarinet framework

## Contract Interactions

```
Satellite/Station Data
         ↓
    UHI Oracle
         ↓
Nocturnal Heat Burden ← Population Data
         ↓
  Resilience Payouts → Cooling Centers
```

## Getting Started

### Prerequisites
- Clarinet installed
- Node.js and npm
- Stacks wallet for contract deployment

### Installation

```bash
git clone <repository-url>
cd Urban-Heat-Island-Relief-Index
npm install
```

### Testing

```bash
clarinet check
clarinet test
```

### Deployment

```bash
clarinet deploy
```

## Data Integration

The system accepts heat data from:
- **MODIS/VIIRS**: Satellite thermal imagery
- **NOAA Stations**: Ground truth temperature measurements
- **ERA5 Reanalysis**: Historical and forecasted climate data
- **Municipal IoT**: Urban sensor networks

## Impact Metrics

- Population protected from extreme heat
- Cooling centers funded during heat waves
- Heat-related emergency room visits prevented
- Economic losses mitigated

## Roadmap

- [x] Core contract development
- [ ] Multi-city pilot program
- [ ] Integration with real-time satellite feeds
- [ ] Mobile alert system for vulnerable populations
- [ ] Machine learning for heat prediction
- [ ] Cross-chain bridge for multi-network support

## Contributing

We welcome contributions from climate scientists, blockchain developers, and urban planning experts. Please see CONTRIBUTING.md for guidelines.

## License

MIT License - See LICENSE file for details

## Contact

For partnerships, data integration, or technical questions, please open an issue or contact the development team.

## Acknowledgments

Built to address the growing urban heat crisis and provide automated, transparent relief to vulnerable populations during extreme weather events.
