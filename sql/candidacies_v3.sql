-- BallotReady candidacies_v3 into raw.ballotready.candidacies_v3, as sp_ballotready_loader.
-- USE CATALOG is the first statement because the loader has no usable default catalog.
-- The cutoff never moves; PATTERN _good_party_ skips BallotReady's _test files.
USE CATALOG raw;

CREATE TABLE IF NOT EXISTS raw.ballotready.candidacies_v3 (
  `id` STRING,
  `tier` STRING,
  `urls` STRING,
  `email` STRING,
  `level` STRING,
  `mtfcc` STRING,
  `phone` STRING,
  `state` STRING,
  `geo_id` STRING,
  `suffix` STRING,
  `parties` STRING,
  `race_id` STRING,
  `nickname` STRING,
  `image_url` STRING,
  `is_runoff` STRING,
  `last_name` STRING,
  `first_name` STRING,
  `is_primary` STRING,
  `election_id` STRING,
  `geofence_id` STRING,
  `is_judicial` STRING,
  `middle_name` STRING,
  `position_id` STRING,
  `candidacy_id` STRING,
  `candidate_id` STRING,
  `election_day` STRING,
  `is_retention` STRING,
  `is_unexpired` STRING,
  `election_name` STRING,
  `position_name` STRING,
  `sub_area_name` STRING,
  `sub_area_value` STRING,
  `election_result` STRING,
  `number_of_seats` STRING,
  `candidacy_created_at` STRING,
  `candidacy_updated_at` STRING,
  `geofence_is_not_exact` STRING,
  `normalized_position_id` STRING,
  `sub_area_name_secondary` STRING,
  `normalized_position_name` STRING,
  `sub_area_value_secondary` STRING,
  `_source_file_path` STRING,
  `_source_filename_date` DATE,
  `_source_file_modified_at` TIMESTAMP,
  `_loaded_at` TIMESTAMP,
  `_airbyte_extracted_at` TIMESTAMP
);

COPY INTO raw.ballotready.candidacies_v3
FROM (
  SELECT
    CAST(`id` AS STRING) AS `id`,
    CAST(`tier` AS STRING) AS `tier`,
    CAST(`urls` AS STRING) AS `urls`,
    CAST(`email` AS STRING) AS `email`,
    CAST(`level` AS STRING) AS `level`,
    CAST(`mtfcc` AS STRING) AS `mtfcc`,
    CAST(`phone` AS STRING) AS `phone`,
    CAST(`state` AS STRING) AS `state`,
    CAST(`geo_id` AS STRING) AS `geo_id`,
    CAST(`suffix` AS STRING) AS `suffix`,
    CAST(`parties` AS STRING) AS `parties`,
    CAST(`race_id` AS STRING) AS `race_id`,
    CAST(`nickname` AS STRING) AS `nickname`,
    CAST(`image_url` AS STRING) AS `image_url`,
    CAST(`is_runoff` AS STRING) AS `is_runoff`,
    CAST(`last_name` AS STRING) AS `last_name`,
    CAST(`first_name` AS STRING) AS `first_name`,
    CAST(`is_primary` AS STRING) AS `is_primary`,
    CAST(`election_id` AS STRING) AS `election_id`,
    CAST(`geofence_id` AS STRING) AS `geofence_id`,
    CAST(`is_judicial` AS STRING) AS `is_judicial`,
    CAST(`middle_name` AS STRING) AS `middle_name`,
    CAST(`position_id` AS STRING) AS `position_id`,
    CAST(`candidacy_id` AS STRING) AS `candidacy_id`,
    CAST(`candidate_id` AS STRING) AS `candidate_id`,
    CAST(`election_day` AS STRING) AS `election_day`,
    CAST(`is_retention` AS STRING) AS `is_retention`,
    CAST(`is_unexpired` AS STRING) AS `is_unexpired`,
    CAST(`election_name` AS STRING) AS `election_name`,
    CAST(`position_name` AS STRING) AS `position_name`,
    CAST(`sub_area_name` AS STRING) AS `sub_area_name`,
    CAST(`sub_area_value` AS STRING) AS `sub_area_value`,
    CAST(`election_result` AS STRING) AS `election_result`,
    CAST(`number_of_seats` AS STRING) AS `number_of_seats`,
    CAST(`candidacy_created_at` AS STRING) AS `candidacy_created_at`,
    CAST(`candidacy_updated_at` AS STRING) AS `candidacy_updated_at`,
    CAST(`geofence_is_not_exact` AS STRING) AS `geofence_is_not_exact`,
    CAST(`normalized_position_id` AS STRING) AS `normalized_position_id`,
    CAST(`sub_area_name_secondary` AS STRING) AS `sub_area_name_secondary`,
    CAST(`normalized_position_name` AS STRING) AS `normalized_position_name`,
    CAST(`sub_area_value_secondary` AS STRING) AS `sub_area_value_secondary`,
    _metadata.file_path AS _source_file_path,
    CAST(try_to_timestamp(
           regexp_extract(_metadata.file_name, '([0-9]{4}_[0-9]{2}_[0-9]{2})', 1),
           'yyyy_MM_dd'
         ) AS DATE) AS _source_filename_date,
    _metadata.file_modification_time AS _source_file_modified_at,
    current_timestamp() AS _loaded_at,
    CAST(_metadata.file_modification_time AS TIMESTAMP) AS _airbyte_extracted_at
  FROM 's3://goodparty-ballotready/'
)
FILEFORMAT = CSV
PATTERN = 'candidacies_v3_good_party_*'
FORMAT_OPTIONS (
  'header' = 'true',
  'modifiedAfter' = '2026-11-16T10:16:56.000Z',
  'multiLine' = 'true',
  'escape' = '"',
  'mode' = 'FAILFAST'
)
-- Safe because the projection above is explicit: it can only widen the table by a
-- column a later line names on purpose.
COPY_OPTIONS ('mergeSchema' = 'true');

-- The one candidacy vintage missing from Airbyte's tables (2025-08-04), loaded once so the
-- cutover CI can report what it adds. A no-op after its first success: COPY INTO skips
-- loaded files.
COPY INTO raw.ballotready.candidacies_v3
FROM (
  SELECT
    CAST(`id` AS STRING) AS `id`,
    CAST(`tier` AS STRING) AS `tier`,
    CAST(`urls` AS STRING) AS `urls`,
    CAST(`email` AS STRING) AS `email`,
    CAST(`level` AS STRING) AS `level`,
    CAST(`mtfcc` AS STRING) AS `mtfcc`,
    CAST(`phone` AS STRING) AS `phone`,
    CAST(`state` AS STRING) AS `state`,
    CAST(`geo_id` AS STRING) AS `geo_id`,
    CAST(`suffix` AS STRING) AS `suffix`,
    CAST(`parties` AS STRING) AS `parties`,
    CAST(`race_id` AS STRING) AS `race_id`,
    CAST(`nickname` AS STRING) AS `nickname`,
    CAST(`image_url` AS STRING) AS `image_url`,
    CAST(`is_runoff` AS STRING) AS `is_runoff`,
    CAST(`last_name` AS STRING) AS `last_name`,
    CAST(`first_name` AS STRING) AS `first_name`,
    CAST(`is_primary` AS STRING) AS `is_primary`,
    CAST(`election_id` AS STRING) AS `election_id`,
    CAST(`geofence_id` AS STRING) AS `geofence_id`,
    CAST(`is_judicial` AS STRING) AS `is_judicial`,
    CAST(`middle_name` AS STRING) AS `middle_name`,
    CAST(`position_id` AS STRING) AS `position_id`,
    CAST(`candidacy_id` AS STRING) AS `candidacy_id`,
    CAST(`candidate_id` AS STRING) AS `candidate_id`,
    CAST(`election_day` AS STRING) AS `election_day`,
    CAST(`is_retention` AS STRING) AS `is_retention`,
    CAST(`is_unexpired` AS STRING) AS `is_unexpired`,
    CAST(`election_name` AS STRING) AS `election_name`,
    CAST(`position_name` AS STRING) AS `position_name`,
    CAST(`sub_area_name` AS STRING) AS `sub_area_name`,
    CAST(`sub_area_value` AS STRING) AS `sub_area_value`,
    CAST(`election_result` AS STRING) AS `election_result`,
    CAST(`number_of_seats` AS STRING) AS `number_of_seats`,
    CAST(`candidacy_created_at` AS STRING) AS `candidacy_created_at`,
    CAST(`candidacy_updated_at` AS STRING) AS `candidacy_updated_at`,
    CAST(`geofence_is_not_exact` AS STRING) AS `geofence_is_not_exact`,
    CAST(`normalized_position_id` AS STRING) AS `normalized_position_id`,
    CAST(`sub_area_name_secondary` AS STRING) AS `sub_area_name_secondary`,
    CAST(`normalized_position_name` AS STRING) AS `normalized_position_name`,
    CAST(`sub_area_value_secondary` AS STRING) AS `sub_area_value_secondary`,
    _metadata.file_path AS _source_file_path,
    CAST(try_to_timestamp(
           regexp_extract(_metadata.file_name, '([0-9]{4}_[0-9]{2}_[0-9]{2})', 1),
           'yyyy_MM_dd'
         ) AS DATE) AS _source_filename_date,
    _metadata.file_modification_time AS _source_file_modified_at,
    current_timestamp() AS _loaded_at,
    CAST(_metadata.file_modification_time AS TIMESTAMP) AS _airbyte_extracted_at
    FROM 's3://goodparty-ballotready/'
)
FILEFORMAT = CSV
FILES = (
    'candidacies_v3_good_party_dbV88_2025_08_04_08_30_08.csv'
)
FORMAT_OPTIONS ('header' = 'true', 'multiLine' = 'true', 'escape' = '"', 'mode' = 'FAILFAST')
COPY_OPTIONS ('mergeSchema' = 'true');
