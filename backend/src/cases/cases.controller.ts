import { Body, Controller, Get, HttpCode, Param, ParseUUIDPipe, Patch, Post, Query } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { CasesService } from './cases.service';
import { AssignCaseDto, CaseQueryDto, CreateCaseDto, ReviewCommentDto, TransitionDto, UpdateCaseDto } from './dto/case.dto';
import { AuthUser, CurrentUser, Roles } from '../common/decorators/auth.decorators';

@ApiTags('Cases') @ApiBearerAuth()
@Controller({ path: 'cases', version: '1' })
export class CasesController {
  constructor(private readonly cases: CasesService) {}

  @Get() @ApiOperation({ summary: 'List cases (engineers see only their assigned cases)' })
  list(@CurrentUser() user: AuthUser, @Query() q: CaseQueryDto) {
    return this.cases.list(user, q);
  }

  @Post() @Roles('ADMIN') @ApiOperation({ summary: 'Create a valuation case' })
  create(@CurrentUser() user: AuthUser, @Body() dto: CreateCaseDto) {
    return this.cases.create(user, dto);
  }

  @Get(':id')
  get(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return this.cases.get(user, id);
  }

  @Patch(':id') @Roles('ADMIN')
  update(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: UpdateCaseDto) {
    return this.cases.update(user, id, dto);
  }

  @Post(':id/assign') @Roles('ADMIN') @HttpCode(200)
  assign(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: AssignCaseDto) {
    return this.cases.assign(user, id, dto);
  }

  @Post(':id/transitions') @HttpCode(200)
  @ApiOperation({ summary: 'Workflow action: start, submit, start_review, approve, request_correction, reject, resubmit, cancel' })
  transition(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: TransitionDto) {
    return this.cases.transition(user, id, dto);
  }

  @Get(':id/submission-check') @ApiOperation({ summary: 'List what is still missing before the case can be submitted' })
  async submissionCheck(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    await this.cases.history(user, id); // authorizes
    const problems = await this.cases.submissionProblems(id);
    return { ready: problems.length === 0, problems };
  }

  @Get(':id/history')
  history(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    return this.cases.history(user, id);
  }

  @Post(':id/review-comments') @Roles('ADMIN')
  addComment(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: ReviewCommentDto) {
    return this.cases.addReviewComment(user, id, dto);
  }

  @Post(':id/review-comments/:commentId/resolve') @HttpCode(200)
  resolveComment(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Param('commentId', ParseUUIDPipe) commentId: string) {
    return this.cases.resolveReviewComment(user, id, commentId);
  }
}
