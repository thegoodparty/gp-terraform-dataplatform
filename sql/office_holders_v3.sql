-- office_holders_v3: BallotReady's weekly full CSV export into raw.ballotready.office_holders_v3
--
-- Run as sp_ballotready_loader by the ballotready-s3-load job, one task per stream, so
-- a vendor column change fails this stream alone and the other two still load.
--
-- The cutoff is a constant, which is what keeps the load to vintages after the Airbyte
-- freeze. COPY INTO remembers which files it loaded, so a re-run is a no-op and the
-- cutoff never needs to move. A run where no file matches the cutoff fails rather than
-- returning zero rows; six files already sit past it, so that cannot happen here.
--
-- PATTERN takes _good_party_ rather than the bare stream prefix, which is what excludes
-- the two 2023-12 and 2024-01 _test files. Every delivery since 2024-07 carries it. If
-- BallotReady changes the naming, this loads nothing and the source's 10-day freshness
-- warn is what catches it.

BEGIN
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
  FORMAT_OPTIONS ('header' = 'true', 'modifiedAfter' = '2026-11-16T10:16:56.000Z')
  -- Safe because the projection above is explicit: it can only widen the table by a
  -- column a later line names on purpose.
  COPY_OPTIONS ('mergeSchema' = 'true');
END
