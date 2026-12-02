# Meal Planning and Groceries

Understand how plans, suggestions, and grocery lists relate.

## Plans and slots

A `MealPlan` stores its slots and grocery items as JSON strings. Each `MealPlanSlot` identifies a date and meal, an optional recipe ID, serving count, note, and skipped and leftovers flags. A draft slot additionally tracks the suggested recipe and converts to a saved slot.

`MealPlanSuggestionService` optionally asks the on-device model for selections, validates returned recipe and slot identifiers, and fills missing slots using local scoring. It can adjust portions and mark later meals as leftovers. The returned `usedAI` flag indicates whether model selections were obtained, not that every slot was filled by the model. Model availability and user choices affect the path taken.

## Grocery construction

`GroceryListBuilder.build(slots:recipes:)` skips skipped and leftover slots and slots whose recipe is unavailable. It scales ingredient amounts by planned servings relative to recipe servings, normalizes names and compatible measurements, and groups the resulting items. Nonfinite or negative quantities are treated as zero. The normalization step also assigns categories and sorts the output.

A grocery list is stored on the plan, so callers must rebuild it when changes to slots or recipes should be reflected. Calendar context and Reminders integration are handled by `MealPlannerSystemServices` and depend on system authorization.
