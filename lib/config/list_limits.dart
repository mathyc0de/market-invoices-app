/// Maximum number of items in a price list (`precos`).
const int maxPriceListItems = 228;

/// Maximum number of items in a sales list (`vendas`).
const int maxSellListItems = 57;

/// Item limit for a list that belongs to a commerce of [commerceType].
int maxItemsForCommerceType(String commerceType) =>
    commerceType == 'precos' ? maxPriceListItems : maxSellListItems;
