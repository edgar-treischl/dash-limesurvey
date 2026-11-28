<?php

Yii::import('application.commands.ImportSurveyCommand', true);

class SeedExampleCommand extends ImportSurveyCommand
{
    public function run($args)
    {
        $settings = SurveyLanguageSetting::model()->findByAttributes([
            'surveyls_title' => 'Example feedback survey',
            'surveyls_language' => 'en',
        ]);
        if ($settings !== null) {
            echo "Example survey already exists (ID {$settings->surveyls_survey_id}).\n";
            return 0;
        }

        $admin = User::model()->findByAttributes(['users_name' => getenv('ADMIN_USER')]);
        if ($admin === null) {
            fwrite(STDERR, "Cannot seed example survey: configured administrator not found.\n");
            return 1;
        }

        $transaction = Yii::app()->db->beginTransaction();
        try {
            $result = $this->importFile('/opt/limesurvey-examples/feedback-survey.lss', null);
            if (!is_array($result) || !isset($result['newsid']) || !empty($result['error'])) {
                throw new RuntimeException($result['error'] ?? 'Example survey import failed.');
            }
            $survey = Survey::model()->findByPk($result['newsid']);
            $survey->owner_id = $admin->uid;
            if (!$survey->save()) {
                throw new RuntimeException('Cannot assign example survey owner: ' . json_encode($survey->getErrors()));
            }
            $transaction->commit();
            echo "Imported example feedback survey (ID {$survey->sid}).\n";
            return 0;
        } catch (Throwable $error) {
            $transaction->rollback();
            throw $error;
        }
    }
}
