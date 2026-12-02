-- BallotReady office_holders_v3 into raw.ballotready.office_holders_v3, as sp_ballotready_loader.
-- USE CATALOG is the first statement because the loader has no usable default catalog.
-- The cutoff never moves; PATTERN _good_party_ skips BallotReady's _test files.
USE CATALOG raw;

CREATE TABLE IF NOT EXISTS raw.ballotready.office_holders_v3 (
  `id` STRING,
  `tier` STRING,
  `urls` STRING,
  `level` STRING,
  `mtfcc` STRING,
  `state` STRING,
  `end_at` STRING,
  `geo_id` STRING,
  `suffix` STRING,
  `bio_text` STRING,
  `contacts` STRING,
  `nickname` STRING,
  `start_at` STRING,
  `appointed` STRING,
  `image_url` STRING,
  `is_vacant` STRING,
  `last_name` STRING,
  `first_name` STRING,
  `geofence_id` STRING,
  `is_judicial` STRING,
  `middle_name` STRING,
  `party_names` STRING,
  `position_id` STRING,
  `candidacy_id` STRING,
  `candidate_id` STRING,
  `is_off_cycle` STRING,
  `office_title` STRING,
  `position_name` STRING,
  `sub_area_name` STRING,
  `sub_area_value` STRING,
  `number_of_seats` STRING,
  `office_holder_id` STRING,
  `graphql_person_id` STRING,
  `term_date_specificity` STRING,
  `normalized_position_id` STRING,
  `sub_area_name_secondary` STRING,
  `normalized_position_name` STRING,
  `office_holder_created_at` STRING,
  `office_holder_updated_at` STRING,
  `sub_area_value_secondary` STRING,
  `office_holder_mailing_zip` STRING,
  `office_holder_mailing_city` STRING,
  `office_holder_mailing_state` STRING,
  `office_holder_mailing_address_line_1` STRING,
  `office_holder_mailing_address_line_2` STRING,
  `_source_file_path` STRING,
  `_source_filename_date` DATE,
  `_source_file_modified_at` TIMESTAMP,
  `_loaded_at` TIMESTAMP,
  `_airbyte_extracted_at` TIMESTAMP
);

COPY INTO raw.ballotready.office_holders_v3
FROM (
  SELECT
    CAST(`id` AS STRING) AS `id`,
    CAST(`tier` AS STRING) AS `tier`,
    CAST(`urls` AS STRING) AS `urls`,
    CAST(`level` AS STRING) AS `level`,
    CAST(`mtfcc` AS STRING) AS `mtfcc`,
    CAST(`state` AS STRING) AS `state`,
    CAST(`end_at` AS STRING) AS `end_at`,
    CAST(`geo_id` AS STRING) AS `geo_id`,
    CAST(`suffix` AS STRING) AS `suffix`,
    CAST(`bio_text` AS STRING) AS `bio_text`,
    CAST(`contacts` AS STRING) AS `contacts`,
    CAST(`nickname` AS STRING) AS `nickname`,
    CAST(`start_at` AS STRING) AS `start_at`,
    CAST(`appointed` AS STRING) AS `appointed`,
    CAST(`image_url` AS STRING) AS `image_url`,
    CAST(`is_vacant` AS STRING) AS `is_vacant`,
    CAST(`last_name` AS STRING) AS `last_name`,
    CAST(`first_name` AS STRING) AS `first_name`,
    CAST(`geofence_id` AS STRING) AS `geofence_id`,
    CAST(`is_judicial` AS STRING) AS `is_judicial`,
    CAST(`middle_name` AS STRING) AS `middle_name`,
    CAST(`party_names` AS STRING) AS `party_names`,
    CAST(`position_id` AS STRING) AS `position_id`,
    CAST(`candidacy_id` AS STRING) AS `candidacy_id`,
    CAST(`candidate_id` AS STRING) AS `candidate_id`,
    CAST(`is_off_cycle` AS STRING) AS `is_off_cycle`,
    CAST(`office_title` AS STRING) AS `office_title`,
    CAST(`position_name` AS STRING) AS `position_name`,
    CAST(`sub_area_name` AS STRING) AS `sub_area_name`,
    CAST(`sub_area_value` AS STRING) AS `sub_area_value`,
    CAST(`number_of_seats` AS STRING) AS `number_of_seats`,
    CAST(`office_holder_id` AS STRING) AS `office_holder_id`,
    CAST(`graphql_person_id` AS STRING) AS `graphql_person_id`,
    CAST(`term_date_specificity` AS STRING) AS `term_date_specificity`,
    CAST(`normalized_position_id` AS STRING) AS `normalized_position_id`,
    CAST(`sub_area_name_secondary` AS STRING) AS `sub_area_name_secondary`,
    CAST(`normalized_position_name` AS STRING) AS `normalized_position_name`,
    CAST(`office_holder_created_at` AS STRING) AS `office_holder_created_at`,
    CAST(`office_holder_updated_at` AS STRING) AS `office_holder_updated_at`,
    CAST(`sub_area_value_secondary` AS STRING) AS `sub_area_value_secondary`,
    CAST(`office_holder_mailing_zip` AS STRING) AS `office_holder_mailing_zip`,
    CAST(`office_holder_mailing_city` AS STRING) AS `office_holder_mailing_city`,
    CAST(`office_holder_mailing_state` AS STRING) AS `office_holder_mailing_state`,
    CAST(`office_holder_mailing_address_line_1` AS STRING) AS `office_holder_mailing_address_line_1`,
    CAST(`office_holder_mailing_address_line_2` AS STRING) AS `office_holder_mailing_address_line_2`,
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
PATTERN = 'office_holders_v3_good_party_*'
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
-- One-time: the six 2025 deliveries, which predate bio_text, graphql_person_id and
-- image_url. Those are projected as typed NULLs. A no-op after its first success.
COPY INTO raw.ballotready.office_holders_v3
FROM (
  SELECT
    CAST(`id` AS STRING) AS `id`,
    CAST(`tier` AS STRING) AS `tier`,
    CAST(`urls` AS STRING) AS `urls`,
    CAST(`level` AS STRING) AS `level`,
    CAST(`mtfcc` AS STRING) AS `mtfcc`,
    CAST(`state` AS STRING) AS `state`,
    CAST(`end_at` AS STRING) AS `end_at`,
    CAST(`geo_id` AS STRING) AS `geo_id`,
    CAST(`suffix` AS STRING) AS `suffix`,
    CAST(NULL AS STRING) AS `bio_text`,
    CAST(`contacts` AS STRING) AS `contacts`,
    CAST(`nickname` AS STRING) AS `nickname`,
    CAST(`start_at` AS STRING) AS `start_at`,
    CAST(`appointed` AS STRING) AS `appointed`,
    CAST(NULL AS STRING) AS `image_url`,
    CAST(`is_vacant` AS STRING) AS `is_vacant`,
    CAST(`last_name` AS STRING) AS `last_name`,
    CAST(`first_name` AS STRING) AS `first_name`,
    CAST(`geofence_id` AS STRING) AS `geofence_id`,
    CAST(`is_judicial` AS STRING) AS `is_judicial`,
    CAST(`middle_name` AS STRING) AS `middle_name`,
    CAST(`party_names` AS STRING) AS `party_names`,
    CAST(`position_id` AS STRING) AS `position_id`,
    CAST(`candidacy_id` AS STRING) AS `candidacy_id`,
    CAST(`candidate_id` AS STRING) AS `candidate_id`,
    CAST(`is_off_cycle` AS STRING) AS `is_off_cycle`,
    CAST(`office_title` AS STRING) AS `office_title`,
    CAST(`position_name` AS STRING) AS `position_name`,
    CAST(`sub_area_name` AS STRING) AS `sub_area_name`,
    CAST(`sub_area_value` AS STRING) AS `sub_area_value`,
    CAST(`number_of_seats` AS STRING) AS `number_of_seats`,
    CAST(`office_holder_id` AS STRING) AS `office_holder_id`,
    CAST(NULL AS STRING) AS `graphql_person_id`,
    CAST(`term_date_specificity` AS STRING) AS `term_date_specificity`,
    CAST(`normalized_position_id` AS STRING) AS `normalized_position_id`,
    CAST(`sub_area_name_secondary` AS STRING) AS `sub_area_name_secondary`,
    CAST(`normalized_position_name` AS STRING) AS `normalized_position_name`,
    CAST(`office_holder_created_at` AS STRING) AS `office_holder_created_at`,
    CAST(`office_holder_updated_at` AS STRING) AS `office_holder_updated_at`,
    CAST(`sub_area_value_secondary` AS STRING) AS `sub_area_value_secondary`,
    CAST(`office_holder_mailing_zip` AS STRING) AS `office_holder_mailing_zip`,
    CAST(`office_holder_mailing_city` AS STRING) AS `office_holder_mailing_city`,
    CAST(`office_holder_mailing_state` AS STRING) AS `office_holder_mailing_state`,
    CAST(`office_holder_mailing_address_line_1` AS STRING) AS `office_holder_mailing_address_line_1`,
    CAST(`office_holder_mailing_address_line_2` AS STRING) AS `office_holder_mailing_address_line_2`,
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
    'office_holders_v3_good_party_fBdZR_2025_07_21_08_00_08.csv',
    'office_holders_v3_good_party_PacTL_2025_09_01_08_00_33.csv',
    'office_holders_v3_good_party_Rcq1o_2025_09_08_08_00_33.csv',
    'office_holders_v3_good_party_kfTR5_2025_10_27_08_00_21.csv',
    'office_holders_v3_good_party_XpZNi_2025_11_03_08_00_29.csv',
    'office_holders_v3_good_party_Qcjr5_2025_11_10_08_00_27.csv'
)
FORMAT_OPTIONS ('header' = 'true', 'multiLine' = 'true', 'escape' = '"', 'mode' = 'FAILFAST')
COPY_OPTIONS ('mergeSchema' = 'true');

-- One-time: the 2026-03-09 delivery, which predates bio_text and image_url. Those
-- are projected as typed NULLs. A no-op after its first success.
COPY INTO raw.ballotready.office_holders_v3
FROM (
  SELECT
    CAST(`id` AS STRING) AS `id`,
    CAST(`tier` AS STRING) AS `tier`,
    CAST(`urls` AS STRING) AS `urls`,
    CAST(`level` AS STRING) AS `level`,
    CAST(`mtfcc` AS STRING) AS `mtfcc`,
    CAST(`state` AS STRING) AS `state`,
    CAST(`end_at` AS STRING) AS `end_at`,
    CAST(`geo_id` AS STRING) AS `geo_id`,
    CAST(`suffix` AS STRING) AS `suffix`,
    CAST(NULL AS STRING) AS `bio_text`,
    CAST(`contacts` AS STRING) AS `contacts`,
    CAST(`nickname` AS STRING) AS `nickname`,
    CAST(`start_at` AS STRING) AS `start_at`,
    CAST(`appointed` AS STRING) AS `appointed`,
    CAST(NULL AS STRING) AS `image_url`,
    CAST(`is_vacant` AS STRING) AS `is_vacant`,
    CAST(`last_name` AS STRING) AS `last_name`,
    CAST(`first_name` AS STRING) AS `first_name`,
    CAST(`geofence_id` AS STRING) AS `geofence_id`,
    CAST(`is_judicial` AS STRING) AS `is_judicial`,
    CAST(`middle_name` AS STRING) AS `middle_name`,
    CAST(`party_names` AS STRING) AS `party_names`,
    CAST(`position_id` AS STRING) AS `position_id`,
    CAST(`candidacy_id` AS STRING) AS `candidacy_id`,
    CAST(`candidate_id` AS STRING) AS `candidate_id`,
    CAST(`is_off_cycle` AS STRING) AS `is_off_cycle`,
    CAST(`office_title` AS STRING) AS `office_title`,
    CAST(`position_name` AS STRING) AS `position_name`,
    CAST(`sub_area_name` AS STRING) AS `sub_area_name`,
    CAST(`sub_area_value` AS STRING) AS `sub_area_value`,
    CAST(`number_of_seats` AS STRING) AS `number_of_seats`,
    CAST(`office_holder_id` AS STRING) AS `office_holder_id`,
    CAST(`graphql_person_id` AS STRING) AS `graphql_person_id`,
    CAST(`term_date_specificity` AS STRING) AS `term_date_specificity`,
    CAST(`normalized_position_id` AS STRING) AS `normalized_position_id`,
    CAST(`sub_area_name_secondary` AS STRING) AS `sub_area_name_secondary`,
    CAST(`normalized_position_name` AS STRING) AS `normalized_position_name`,
    CAST(`office_holder_created_at` AS STRING) AS `office_holder_created_at`,
    CAST(`office_holder_updated_at` AS STRING) AS `office_holder_updated_at`,
    CAST(`sub_area_value_secondary` AS STRING) AS `sub_area_value_secondary`,
    CAST(`office_holder_mailing_zip` AS STRING) AS `office_holder_mailing_zip`,
    CAST(`office_holder_mailing_city` AS STRING) AS `office_holder_mailing_city`,
    CAST(`office_holder_mailing_state` AS STRING) AS `office_holder_mailing_state`,
    CAST(`office_holder_mailing_address_line_1` AS STRING) AS `office_holder_mailing_address_line_1`,
    CAST(`office_holder_mailing_address_line_2` AS STRING) AS `office_holder_mailing_address_line_2`,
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
    'office_holders_v3_good_party_ZWZWl_2026_03_09_08_30_05.csv'
)
FORMAT_OPTIONS ('header' = 'true', 'multiLine' = 'true', 'escape' = '"', 'mode' = 'FAILFAST')
COPY_OPTIONS ('mergeSchema' = 'true');

-- One-time: the 2026-05-25 and 2026-11-02 deliveries, which carry all 45 columns.
-- A no-op after its first success.
COPY INTO raw.ballotready.office_holders_v3
FROM (
  SELECT
    CAST(`id` AS STRING) AS `id`,
    CAST(`tier` AS STRING) AS `tier`,
    CAST(`urls` AS STRING) AS `urls`,
    CAST(`level` AS STRING) AS `level`,
    CAST(`mtfcc` AS STRING) AS `mtfcc`,
    CAST(`state` AS STRING) AS `state`,
    CAST(`end_at` AS STRING) AS `end_at`,
    CAST(`geo_id` AS STRING) AS `geo_id`,
    CAST(`suffix` AS STRING) AS `suffix`,
    CAST(`bio_text` AS STRING) AS `bio_text`,
    CAST(`contacts` AS STRING) AS `contacts`,
    CAST(`nickname` AS STRING) AS `nickname`,
    CAST(`start_at` AS STRING) AS `start_at`,
    CAST(`appointed` AS STRING) AS `appointed`,
    CAST(`image_url` AS STRING) AS `image_url`,
    CAST(`is_vacant` AS STRING) AS `is_vacant`,
    CAST(`last_name` AS STRING) AS `last_name`,
    CAST(`first_name` AS STRING) AS `first_name`,
    CAST(`geofence_id` AS STRING) AS `geofence_id`,
    CAST(`is_judicial` AS STRING) AS `is_judicial`,
    CAST(`middle_name` AS STRING) AS `middle_name`,
    CAST(`party_names` AS STRING) AS `party_names`,
    CAST(`position_id` AS STRING) AS `position_id`,
    CAST(`candidacy_id` AS STRING) AS `candidacy_id`,
    CAST(`candidate_id` AS STRING) AS `candidate_id`,
    CAST(`is_off_cycle` AS STRING) AS `is_off_cycle`,
    CAST(`office_title` AS STRING) AS `office_title`,
    CAST(`position_name` AS STRING) AS `position_name`,
    CAST(`sub_area_name` AS STRING) AS `sub_area_name`,
    CAST(`sub_area_value` AS STRING) AS `sub_area_value`,
    CAST(`number_of_seats` AS STRING) AS `number_of_seats`,
    CAST(`office_holder_id` AS STRING) AS `office_holder_id`,
    CAST(`graphql_person_id` AS STRING) AS `graphql_person_id`,
    CAST(`term_date_specificity` AS STRING) AS `term_date_specificity`,
    CAST(`normalized_position_id` AS STRING) AS `normalized_position_id`,
    CAST(`sub_area_name_secondary` AS STRING) AS `sub_area_name_secondary`,
    CAST(`normalized_position_name` AS STRING) AS `normalized_position_name`,
    CAST(`office_holder_created_at` AS STRING) AS `office_holder_created_at`,
    CAST(`office_holder_updated_at` AS STRING) AS `office_holder_updated_at`,
    CAST(`sub_area_value_secondary` AS STRING) AS `sub_area_value_secondary`,
    CAST(`office_holder_mailing_zip` AS STRING) AS `office_holder_mailing_zip`,
    CAST(`office_holder_mailing_city` AS STRING) AS `office_holder_mailing_city`,
    CAST(`office_holder_mailing_state` AS STRING) AS `office_holder_mailing_state`,
    CAST(`office_holder_mailing_address_line_1` AS STRING) AS `office_holder_mailing_address_line_1`,
    CAST(`office_holder_mailing_address_line_2` AS STRING) AS `office_holder_mailing_address_line_2`,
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
    'office_holders_v3_good_party_5EHSD_2026_05_25_08_00_07.csv',
    'office_holders_v3_good_party_ywsT1_2026_11_02_08_00_07.csv'
)
FORMAT_OPTIONS ('header' = 'true', 'multiLine' = 'true', 'escape' = '"', 'mode' = 'FAILFAST')
COPY_OPTIONS ('mergeSchema' = 'true');
