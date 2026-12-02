# Recipes and Import

Follow recipe data from a source into the library.

## Recipe model

`Recipe` stores descriptive metadata, serving and timing information, sharing state, optional photo data, and JSON-encoded ingredients, steps, cookbook IDs, and occasion tags. `RecipeIngredient` contains an amount, unit, name, note, and optional section; `RecipeStep` contains a title, detail, and timer duration. Ingredient sections preserve the order in which section titles first appear.

The model initializer clamps servings to at least one, times and calories to nonnegative values, and ratings to zero through five. Decoding a malformed collection falls back to an empty array, so migrations and imports should preserve valid encoded values.

## Import pipeline

`RecipeSourceReader` obtains text from supported URLs and files and uses Vision to recognize text in images and PDF pages when needed. `OnDeviceRecipeAI` can extract a structured draft when Foundation Models is available; `SimpleRecipeParser` provides a text-based extraction path. Both produce `ImportedRecipeDraft`, which is reviewed in the import interface before saving.

The share extension transfers shared input through the app-group queue. `SharedImportQueue.takeNextPending()` consumes a pending payload; it is not the recipe store. Imported recipes become SwiftData models only after the app handles and saves the draft.

## Related code

Recipe editing and display live in `RecipeEditorView` and `RecipeDetailView`. `RecipeDeduplicator` handles duplicate detection, while `RecipePrinting` and `RecipePDFDocument` support output. `IngredientNormalization` and `KitchenQuantity` provide shared ingredient and quantity handling.
