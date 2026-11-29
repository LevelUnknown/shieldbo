extends Node
## (Module "shop", from Stardust Salvage's shop.gd.) The one thing for sale: a one-time "Remove Ads"
## (Config.SHOP_PRODUCT) through Google Play Billing (official GodotGooglePlayBilling plugin).
## Made by the ads module (Services.shop). Android app from Google Play only; everywhere else it does nothing.
## Buying it makes every video reward free. Bought once, kept for good: Google remembers it, so a new phone or a
## reinstall gets it back (checked at every start, when the app comes back, and with the Restore button).
## Set the product up in Play Console: Monetize with Play > Products > One-time products.

signal changed  # owned / price / note changed: Settings redraws
signal bought  # a new purchase just went through (for the stats)

const SAVE_PATH := "user://shop.cfg"
const RESP_OK := 0  # BillingClient.BillingResponseCode.OK
const USER_CANCELED := 1
const ITEM_ALREADY_OWNED := 7
const PURCHASED := 1  # BillingClient.PurchaseState.PURCHASED
const PENDING := 2

var available := false  # Google Play billing is working and the product is on sale here
var owned := false  # bought (saved, so it works offline too)
var pending := false  # paid with a slow method: Google tells us when it clears
var price := ""  # e.g. "A$4.49", from Google, in the player's own currency
var note := ""  # a short message for Settings ("Purchase cancelled", ...)
var _billing: Node
var _restoring := false
var _buying := false


static func saved_owned() -> bool:
	var cfg := ConfigFile.new()
	return cfg.load(SAVE_PATH) == 0 and bool(cfg.get_value("shop", "owned", false))


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	owned = saved_owned()
	if not Engine.has_singleton("GodotGooglePlayBilling"):
		return  # web, PC, editor: nothing for sale
	_billing = BillingClient.new()
	add_child(_billing)
	_billing.connected.connect(_on_connected)
	_billing.query_product_details_response.connect(_on_details)
	_billing.query_purchases_response.connect(_on_purchases)
	_billing.on_purchase_updated.connect(_on_purchase_updated)
	_billing.acknowledge_purchase_response.connect(func(_r: Dictionary) -> void: pass)  # if it failed, the next start tries again
	_billing.start_connection()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and _billing and _billing.is_ready():
		_billing.query_purchases(BillingClient.ProductType.INAPP)


func buy() -> void:
	if owned or not available or _billing == null:
		return
	var r: Dictionary = _billing.purchase(Config.SHOP_PRODUCT)
	if int(r.get("response_code", -99)) != RESP_OK:
		note = "Google Play isn't ready. Try again in a moment."
		changed.emit()
		return
	_buying = true


func restore() -> void:
	if _billing == null:
		return
	if not _billing.is_ready():
		note = "Can't reach Google Play right now."
		changed.emit()
		_billing.start_connection()
		return
	_restoring = true
	note = "Checking your purchases..."
	changed.emit()
	_billing.query_purchases(BillingClient.ProductType.INAPP)


func _on_connected() -> void:
	_billing.query_product_details(PackedStringArray([Config.SHOP_PRODUCT]), BillingClient.ProductType.INAPP)
	_billing.query_purchases(BillingClient.ProductType.INAPP)  # already bought (new phone, reinstall)?


func _on_details(r: Dictionary) -> void:
	if int(r.get("response_code", -1)) != RESP_OK:
		return
	for d in r.get("product_details", []):
		if d is Dictionary and str(d.get("product_id", "")) == Config.SHOP_PRODUCT:
			var offers = d.get("one_time_purchase_offer_details_list")
			if offers is Array and not offers.is_empty() and offers[0] is Dictionary:
				price = str(offers[0].get("formatted_price", ""))
			available = true
	changed.emit()


func _on_purchases(r: Dictionary) -> void:
	var asked := _restoring
	_restoring = false
	if int(r.get("response_code", -1)) != RESP_OK:
		if asked:
			note = "Can't reach Google Play right now."
			changed.emit()
		return
	var found := false
	for p in r.get("purchases", []):
		if p is Dictionary and Config.SHOP_PRODUCT in p.get("product_ids", []):
			found = true
			_take(p, false)
	if not found:
		pending = false
		if owned:
			_set_owned(false)  # refunded: the videos come back
		if asked:
			note = "No purchase found on this Google account."
	elif asked and owned:
		note = "Restored. Thank you!"
	changed.emit()


func _on_purchase_updated(r: Dictionary) -> void:
	var was_buying := _buying
	_buying = false
	var code := int(r.get("response_code", -1))
	if code == RESP_OK:
		for p in r.get("purchases", []):
			if p is Dictionary and Config.SHOP_PRODUCT in p.get("product_ids", []):
				_take(p, was_buying)
	elif code == USER_CANCELED:
		note = "Purchase cancelled."
	elif code == ITEM_ALREADY_OWNED:
		restore()  # bought before (maybe on another phone): get it back
		return
	else:
		note = "The purchase didn't go through. Please try again later."
	changed.emit()


func _take(p: Dictionary, new_buy: bool) -> void:
	var state := int(p.get("purchase_state", 0))
	if state == PURCHASED:
		pending = false
		if not bool(p.get("is_acknowledged", false)):
			_billing.acknowledge_purchase(str(p.get("purchase_token", "")))  # within 3 days or Google refunds it
			new_buy = true
		if not owned:
			_set_owned(true)
			note = "Thank you for supporting the game!"
			if new_buy:
				bought.emit()
				Services.track("purchase", {"product": Config.SHOP_PRODUCT})
	elif state == PENDING:
		pending = true
		note = "Payment pending. It turns on when the payment clears."


func _set_owned(on: bool) -> void:
	owned = on
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	cfg.set_value("shop", "owned", on)
	cfg.save(SAVE_PATH)
	if Services.ads:
		Services.ads.set_no_ads(on)
