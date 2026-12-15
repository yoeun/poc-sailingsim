class_name TradeTabs
extends RefCounted
## Issue #56's trade screen tabs, registered with TradeScreen.register_tab by World.

const MARKET := preload("res://ui/trade/market_tab.tscn")
const CONTRACTS := preload("res://ui/trade/contracts_tab.tscn")
const SERVICES := preload("res://ui/trade/services_tab.tscn")
const BOATYARD := preload("res://ui/trade/boatyard_tab.tscn")


static func register() -> void:
	TradeScreen.register_tab(&"market", "TRADE_TAB_MARKET", 10, MARKET)
	TradeScreen.register_tab(&"contracts", "TRADE_TAB_CONTRACTS", 20, CONTRACTS)
	TradeScreen.register_tab(&"services", "TRADE_TAB_SERVICES", 30, SERVICES)
	TradeScreen.register_tab(&"boatyard", "TRADE_TAB_BOATYARD", 40, BOATYARD)  # #9: marinas only
