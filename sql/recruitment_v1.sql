-- recruitment_v1: BallotReady's weekly full CSV export into raw.ballotready.recruitment_v1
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
  CREATE TABLE IF NOT EXISTS raw.ballotready.recruitment_v1 (
    `id` STRING,
    `tier` STRING,
    `level` STRING,
    `mtfcc` STRING,
    `state` STRING,
    `geo_id` STRING,
    `salary` STRING,
    `race_id` STRING,
    `frequency` STRING,
    `is_runoff` STRING,
    `is_primary` STRING,
    `election_id` STRING,
    `geofence_id` STRING,
    `is_judicial` STRING,
    `position_id` STRING,
    `election_day` STRING,
    `is_retention` STRING,
    `is_unexpired` STRING,
    `election_name` STRING,
    `partisan_type` STRING,
    `position_name` STRING,
    `sub_area_name` STRING,
    `filing_periods` STRING,
    `reference_year` STRING,
    `sub_area_value` STRING,
    `employment_type` STRING,
    `number_of_seats` STRING,
    `race_created_at` STRING,
    `race_updated_at` STRING,
    `filing_phone_number` STRING,
    `filing_requirements` STRING,
    `has_blanket_primary` STRING,
    `position_description` STRING,
    `filing_office_address` STRING,
    `normalized_position_id` STRING,
    `paperwork_instructions` STRING,
    `sub_area_name_secondary` STRING,
    `eligibility_requirements` STRING,
    `normalized_position_name` STRING,
    `sub_area_value_secondary` STRING,
    `has_majority_vote_primary` STRING,
    `_source_file_path` STRING,
    `_source_filename_date` DATE,
    `_source_file_modified_at` TIMESTAMP,
    `_loaded_at` TIMESTAMP,
    `_airbyte_extracted_at` TIMESTAMP
  );

  COPY INTO raw.ballotready.recruitment_v1
  FROM (
    SELECT
      CAST(`id` AS STRING) AS `id`,
      CAST(`tier` AS STRING) AS `tier`,
      CAST(`level` AS STRING) AS `level`,
      CAST(`mtfcc` AS STRING) AS `mtfcc`,
      CAST(`state` AS STRING) AS `state`,
      CAST(`geo_id` AS STRING) AS `geo_id`,
      CAST(`salary` AS STRING) AS `salary`,
      CAST(`race_id` AS STRING) AS `race_id`,
      CAST(`frequency` AS STRING) AS `frequency`,
      CAST(`is_runoff` AS STRING) AS `is_runoff`,
      CAST(`is_primary` AS STRING) AS `is_primary`,
      CAST(`election_id` AS STRING) AS `election_id`,
      CAST(`geofence_id` AS STRING) AS `geofence_id`,
      CAST(`is_judicial` AS STRING) AS `is_judicial`,
      CAST(`position_id` AS STRING) AS `position_id`,
      CAST(`election_day` AS STRING) AS `election_day`,
      CAST(`is_retention` AS STRING) AS `is_retention`,
      CAST(`is_unexpired` AS STRING) AS `is_unexpired`,
      CAST(`election_name` AS STRING) AS `election_name`,
      CAST(`partisan_type` AS STRING) AS `partisan_type`,
      CAST(`position_name` AS STRING) AS `position_name`,
      CAST(`sub_area_name` AS STRING) AS `sub_area_name`,
      CAST(`filing_periods` AS STRING) AS `filing_periods`,
      CAST(`reference_year` AS STRING) AS `reference_year`,
      CAST(`sub_area_value` AS STRING) AS `sub_area_value`,
      CAST(`employment_type` AS STRING) AS `employment_type`,
      CAST(`number_of_seats` AS STRING) AS `number_of_seats`,
      CAST(`race_created_at` AS STRING) AS `race_created_at`,
      CAST(`race_updated_at` AS STRING) AS `race_updated_at`,
      CAST(`filing_phone_number` AS STRING) AS `filing_phone_number`,
      CAST(`filing_requirements` AS STRING) AS `filing_requirements`,
      CAST(`has_blanket_primary` AS STRING) AS `has_blanket_primary`,
      CAST(`position_description` AS STRING) AS `position_description`,
      CAST(`filing_office_address` AS STRING) AS `filing_office_address`,
      CAST(`normalized_position_id` AS STRING) AS `normalized_position_id`,
      CAST(`paperwork_instructions` AS STRING) AS `paperwork_instructions`,
      CAST(`sub_area_name_secondary` AS STRING) AS `sub_area_name_secondary`,
      CAST(`eligibility_requirements` AS STRING) AS `eligibility_requirements`,
      CAST(`normalized_position_name` AS STRING) AS `normalized_position_name`,
      CAST(`sub_area_value_secondary` AS STRING) AS `sub_area_value_secondary`,
      CAST(`has_majority_vote_primary` AS STRING) AS `has_majority_vote_primary`,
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
  PATTERN = 'recruitment_v1_good_party_*'
  FORMAT_OPTIONS ('header' = 'true', 'modifiedAfter' = '2026-11-16T10:16:56.000Z')
  -- Safe because the projection above is explicit: it can only widen the table by a
  -- column a later line names on purpose.
  COPY_OPTIONS ('mergeSchema' = 'true');
END
