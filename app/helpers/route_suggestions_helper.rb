# frozen_string_literal: true

module RouteSuggestionsHelper
  # The pending suggestions naming this recording (docs/dev/SEGMENTS.md),
  # owner-only: the banner is rendered on the owner's page only. A suggestion
  # whose reference already carries a route effort is left out — the owner
  # saved the route from another recording, and the banner has nothing left to
  # offer. Only an effort covering the recording counts: a route matched inside
  # a longer outing does not make that outing the route (§4.4).
  def open_route_suggestions_for(workout)
    RouteSuggestion.pending
      .where(id: RouteSuggestionWorkout.where(workout_id: workout.id).select(:route_suggestion_id))
      .where(
        "route_suggestions.reference_workout_id IS NULL OR route_suggestions.reference_workout_id NOT IN (?)",
        SegmentEffort.route_covering_recording
      )
      .order(:id)
  end
end
