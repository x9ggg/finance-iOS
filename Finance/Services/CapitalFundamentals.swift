import Foundation

// Ticket 08 capital/fundamentals helpers currently live beside providers
// (`EastmoneyProvider` parsers) and in `MarketContent` (period kind, fund-flow sort).
// This file remains as a stable module anchor for the capital-fundamentals ticket
// so concurrent agents can move pure helpers here without rewiring the target.
