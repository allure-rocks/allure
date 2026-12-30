# frozen_string_literal: true

# A message that counts several things (DESIGN.md §3.5): one translated part per
# figure that is not zero, in the singular or the plural, so that nothing reads
# « 1 créés, 0 déjà présents ».
module CountsHelper
  def counted_parts(scope, counts)
    counts.filter_map { |name, count| t("#{scope}.#{name}", count:) if count.positive? }.join(", ")
  end
end
