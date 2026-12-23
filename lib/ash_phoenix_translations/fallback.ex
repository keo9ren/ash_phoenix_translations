defmodule AshPhoenixTranslations.Fallback do
  @moduledoc """
  Handles fallback logic for missing translations.

  Provides a fallback chain:
  1. Requested locale, then its base language for regional locales
  2. Fallback locale (if configured)
  3. Default locale (usually :en)
  4. First available translation
  5. Field name as last resort
  """

  @default_locale :en

  @doc """
  Gets a translation with fallback support.

  Locale keys may be atoms or strings. A nonempty atom entry takes
  precedence over its string equivalent. Nil and empty strings are missing.

  ## Options

    * `:locale` - The requested locale
    * `:fallback` - The fallback locale
    * `:default` - Default value if no translation found
    * `:raise_on_missing` - Raise error if translation missing (default: false)
  """
  def get_translation(translations, locale, opts \\ []) when is_map(translations) do
    locale = normalize_locale(locale)
    fallback = Keyword.get(opts, :fallback, @default_locale)
    default = Keyword.get(opts, :default)
    raise_on_missing = Keyword.get(opts, :raise_on_missing, false)

    # Build fallback chain
    fallback_chain = build_fallback_chain(locale, fallback, Map.keys(translations))

    # Try each locale in the chain
    result =
      Enum.find_value(fallback_chain, fn loc ->
        case exact_translation(translations, loc) do
          nil -> nil
          # Treat empty strings as missing
          "" -> nil
          value -> value
        end
      end)

    cond do
      result ->
        result

      raise_on_missing ->
        raise AshPhoenixTranslations.MissingTranslationError,
          locale: locale,
          available: Map.keys(translations)

      default ->
        default

      true ->
        # Last resort: return first available or nil
        translations
        |> Map.values()
        |> Enum.find(&(&1 && &1 != ""))
    end
  end

  @doc """
  Builds a fallback chain for locale resolution.

  ## Examples

      iex> build_fallback_chain(:fr_CA, :fr, [:en, :fr, :fr_CA, :es])
      [:fr_CA, :fr, :en, :es]
      
      iex> build_fallback_chain(:de, :en, [:en, :es])
      [:de, :en, :es]
  """
  def build_fallback_chain(locale, fallback, available_locales) do
    locale = normalize_locale(locale)
    fallback = normalize_locale(fallback)
    available = Enum.map(available_locales, &normalize_locale/1)

    base =
      case to_string(locale) do
        <<lang::binary-size(2), "_", _rest::binary>> -> normalize_locale(lang)
        _ -> nil
      end

    [locale, base, fallback, @default_locale | available]
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  @doc false
  def exact_translation(nil, _locale), do: nil

  def exact_translation(translations, locale) do
    key = normalize_locale(locale)

    case Map.get(translations, key) do
      blank when blank in [nil, ""] -> Map.get(translations, to_string(key), blank)
      value -> value
    end
  end

  @doc """
  Validates that required translations are present.

  Returns `:ok` or `{:error, missing_locales}`.
  """
  def validate_required(translations, required_locales) when is_map(translations) do
    required = Enum.map(required_locales, &normalize_locale/1)

    missing =
      Enum.filter(required, fn locale ->
        case exact_translation(translations, locale) do
          nil -> true
          "" -> true
          _ -> false
        end
      end)

    if Enum.empty?(missing) do
      :ok
    else
      {:error, missing}
    end
  end

  @doc """
  Checks translation completeness for a resource.

  Returns a report with:
  - Total fields
  - Complete translations
  - Missing translations
  - Coverage percentage
  """
  def completeness_report(resource, locale) do
    translatable_attrs = AshPhoenixTranslations.Info.translatable_attributes(resource)
    locale = normalize_locale(locale)

    report =
      Enum.reduce(translatable_attrs, %{complete: 0, missing: [], total: 0}, fn _attr, acc ->
        # This would need actual data loading in practice
        # For now, just return the structure
        %{
          total: acc.total + 1,
          complete: acc.complete,
          missing: acc.missing
        }
      end)

    %{
      locale: locale,
      total_fields: report.total,
      complete: report.complete,
      missing: report.missing,
      coverage: if(report.total > 0, do: report.complete / report.total * 100, else: 0)
    }
  end

  @doc """
  Merges translations with priority to the first map.

  Useful for combining user translations with defaults.
  """
  def merge_translations(primary, secondary) when is_map(primary) and is_map(secondary) do
    Map.merge(primary, secondary, fn _key, preferred, backup ->
      if preferred in [nil, ""], do: backup, else: preferred
    end)
  end

  def merge_translations(primary, _secondary), do: primary

  # Private functions

  defp normalize_locale(locale) when is_binary(locale) do
    String.to_existing_atom(locale)
  rescue
    ArgumentError -> locale
  end

  defp normalize_locale(locale) when is_atom(locale), do: locale
  defp normalize_locale(_), do: @default_locale
end
